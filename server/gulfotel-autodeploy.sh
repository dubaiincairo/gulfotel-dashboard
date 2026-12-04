#!/bin/bash
# Gulfotel auto-deploy, step 2 of 2 (runs on the Gulfotel server every 5 minutes).
#
# Step 1 is on GitHub: a push to the `live` branch of
#   dubaiincairo/wifada-pms          -> ghcr.io/dubaiincairo/wifada-pms:live
#   dubaiincairo/gulfotel-dashboard  -> ghcr.io/dubaiincairo/gulfotel-dashboard:live
# This script pulls those tags; when one points at a new image it deploys it:
#   Wifada:    backup first (no backup = no update), move the image tag, restart under Coolify, migrate.
#   Dashboard: swap the image, run migrations, health-check; on failure go back to the old image.
# A version that failed once is not retried until a newer one is published.
# Log: /var/log/gulfotel-autodeploy.log   State: /var/lib/gulfotel-autodeploy/
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
LOG=/var/log/gulfotel-autodeploy.log
STATE=/var/lib/gulfotel-autodeploy
mkdir -p "$STATE"
exec 9>/run/gulfotel-autodeploy.lock
flock -n 9 || exit 0
log() { echo "[$(date -u +%FT%TZ)] $*" >> "$LOG"; }

# Stay out of the way of a manual update that is already running.
pgrep -f 'gulfotel-chain.sh|kamra/install.sh' >/dev/null && exit 0
systemctl is-active -q gulfotel-dash-rebuild 2>/dev/null && exit 0

# pull_new NAME IMAGE -> prints the image ID if it is new (not deployed, not failed before)
pull_new() {
  local name=$1 image=$2 out id
  if ! out=$(docker pull -q --platform linux/amd64 "$image" 2>&1); then
    # Log a pull error once, not every 5 minutes.
    if [ "$out" != "$(cat "$STATE/$name.pullerr" 2>/dev/null)" ]; then
      printf '%s' "$out" > "$STATE/$name.pullerr"
      log "$name: cannot download $image (not published yet?): $(echo "$out" | tail -1)"
    fi
    return 1
  fi
  rm -f "$STATE/$name.pullerr"
  id=$(docker image inspect -f '{{.Id}}' "$image")
  [ "$id" = "$(cat "$STATE/$name.deployed" 2>/dev/null)" ] && return 1
  [ "$id" = "$(cat "$STATE/$name.failed" 2>/dev/null)" ] && return 1
  echo "$id"
}
revision() { docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$1" 2>/dev/null | cut -c1-7; }

# ---------------------------------------------------------------- Wifada PMS
W_IMAGE=ghcr.io/dubaiincairo/wifada-pms:live
W_SVC=$(cat /root/coolify-wifada-uuid 2>/dev/null)
w_backend() { docker ps -q -f "name=backend-$W_SVC" | head -1; }
if [ -n "$W_SVC" ] && id=$(pull_new wifada "$W_IMAGE"); then
  # Under Coolify: backup, move the local tag, restart the Coolify service, migrate.
  log "wifada: new version $(revision "$W_IMAGE") - updating (backup, swap, migrate)"
  b=$(w_backend)
  if [ -z "$b" ] || ! docker exec "$b" bench --site all backup --with-files > "$STATE/wifada.last.log" 2>&1; then
    echo "$id" > "$STATE/wifada.failed"
    log "wifada: backup FAILED - nothing changed, see $STATE/wifada.last.log"
  else
    docker tag wifada/pms:current wifada/pms:previous
    docker tag "$W_IMAGE" wifada/pms:current
    curl -s -X POST -H "Authorization: Bearer $(cat /root/coolify-api-token.txt)" \
      "http://127.0.0.1:8000/api/v1/services/$W_SVC/restart" >> "$STATE/wifada.last.log"
    sleep 30; up=""
    for i in $(seq 1 60); do
      b=$(w_backend)
      [ -n "$b" ] && docker exec "$b" bench --version >/dev/null 2>&1 && { up=1; break; }
      sleep 5
    done
    if [ -n "$up" ] && docker exec "$b" bench --site all migrate >> "$STATE/wifada.last.log" 2>&1 \
         && docker exec "$b" bench --site all clear-cache >> "$STATE/wifada.last.log" 2>&1; then
      code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 https://pms.gulfotel.online/pms)
      echo "$id" > "$STATE/wifada.deployed"; rm -f "$STATE/wifada.failed"
      log "wifada: live on $(revision "$W_IMAGE") (site answers $code)"
    else
      echo "$id" > "$STATE/wifada.failed"
      log "wifada: update FAILED after the swap, see $STATE/wifada.last.log (backup taken first; previous image is wifada/pms:previous)"
    fi
  fi
elif [ -z "$W_SVC" ] && id=$(pull_new wifada "$W_IMAGE"); then
  log "wifada: new version $(revision "$W_IMAGE") - updating (backup, swap, migrate)"
  if KAMRA_PULL=1 KAMRA_IMAGE=ghcr.io/dubaiincairo/wifada-pms KAMRA_TAG=live \
       /opt/kamra/install.sh update > "$STATE/wifada.last.log" 2>&1; then
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 https://pms.gulfotel.online/pms)
    echo "$id" > "$STATE/wifada.deployed"; rm -f "$STATE/wifada.failed"
    log "wifada: live on $(revision "$W_IMAGE") (site answers $code)"
  else
    echo "$id" > "$STATE/wifada.failed"
    log "wifada: update FAILED, see $STATE/wifada.last.log (install.sh stops before changing anything if the backup or download fails)"
  fi
fi

# ---------------------------------------------------------------- Dashboard
D_IMAGE=ghcr.io/dubaiincairo/gulfotel-dashboard:live
D_DIR=/opt/gulfotel-dashboard
dash_healthy() {
  local i
  for i in $(seq 1 36); do
    # Rails forces https: say the request came through the https proxy, or it answers 301.
    [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -H 'X-Forwarded-Proto: https' http://127.0.0.1:3000/api)" = 200 ] && return 0
    sleep 5
  done
  return 1
}
set_dash_image() { sed -i "s#^CHATWOOT_IMAGE=.*#CHATWOOT_IMAGE=$1#" "$D_DIR/.env"; }
# Coolify-managed (after server/dashboard-to-coolify.sh): the stack runs the local tag
# gulfotel/dashboard:current; we move the tag and ask Coolify to restart the stack.
COOLIFY_API=http://127.0.0.1:8000/api/v1
coolify() { curl -s -X POST -H "Authorization: Bearer $(cat /root/coolify-api-token.txt)" "$COOLIFY_API/services/$1/$2"; }
D_SVC=$(cat /root/coolify-dashboard-uuid 2>/dev/null)
if [ -n "$D_SVC" ] && id=$(pull_new dashboard "$D_IMAGE"); then
  log "dashboard (Coolify): new version $(revision "$D_IMAGE") - updating"
  docker tag gulfotel/dashboard:current gulfotel/dashboard:previous
  docker tag "$D_IMAGE" gulfotel/dashboard:current
  coolify "$D_SVC" restart >> "$STATE/dashboard.last.log"; echo >> "$STATE/dashboard.last.log"
  sleep 20
  rails=$(docker ps -q -f "name=gulfotel-rails-$D_SVC" | head -1)
  if dash_healthy && [ -n "$rails" ] \
     && docker exec "$rails" bundle exec rails db:chatwoot_prepare >> "$STATE/dashboard.last.log" 2>&1; then
    echo "$id" > "$STATE/dashboard.deployed"; rm -f "$STATE/dashboard.failed"
    log "dashboard: live on $(revision "$D_IMAGE")"
  else
    echo "$id" > "$STATE/dashboard.failed"
    log "dashboard: update FAILED, going back to the previous version (see $STATE/dashboard.last.log)"
    docker tag gulfotel/dashboard:previous gulfotel/dashboard:current
    coolify "$D_SVC" restart >> "$STATE/dashboard.last.log"; sleep 20
    dash_healthy && log "dashboard: previous version running again" || log "dashboard: previous version NOT answering - needs a person"
  fi
elif [ -z "$D_SVC" ] && id=$(pull_new dashboard "$D_IMAGE"); then
  log "dashboard: new version $(revision "$D_IMAGE") - updating"
  cd "$D_DIR"
  # Keep the running image under a fixed name so we can go back to it.
  old=$(docker inspect -f '{{.Image}}' gulfotel-gulfotel-rails-1 2>/dev/null)
  [ -n "$old" ] && docker tag "$old" gulfotel/dashboard:previous
  set_dash_image "$D_IMAGE"
  if docker compose up -d >> "$STATE/dashboard.last.log" 2>&1 \
     && docker compose exec -T gulfotel-rails bundle exec rails db:chatwoot_prepare >> "$STATE/dashboard.last.log" 2>&1 \
     && dash_healthy; then
    echo "$id" > "$STATE/dashboard.deployed"; rm -f "$STATE/dashboard.failed"
    log "dashboard: live on $(revision "$D_IMAGE")"
  else
    echo "$id" > "$STATE/dashboard.failed"
    log "dashboard: update FAILED, going back to the previous version (see $STATE/dashboard.last.log)"
    set_dash_image gulfotel/dashboard:previous
    docker compose up -d >> "$STATE/dashboard.last.log" 2>&1
    dash_healthy && log "dashboard: previous version running again" || log "dashboard: previous version NOT answering - needs a person"
  fi
fi

docker image prune -f > /dev/null 2>&1
exit 0
