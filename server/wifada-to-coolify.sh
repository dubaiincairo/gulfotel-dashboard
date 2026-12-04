#!/bin/bash
# Move Wifada PMS (pms.gulfotel.online/pms) under Coolify management.
# Same image, same data volumes (database, sites, queue), same port 127.0.0.1:8080 -> Caddy unchanged.
# The image runs from a local tag (wifada/pms:current) that gulfotel-autodeploy.sh moves forward.
# Takes a full backup first; puts the old compose stack back if the new one does not answer.
set -u
exec > /var/log/coolify-wifada.log 2>&1
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
K=/opt/kamra
C(){ docker compose --project-name kamra --env-file $K/kamra.env \
  -f $K/frappe_docker/compose.yaml -f $K/frappe_docker/overrides/compose.mariadb.yaml \
  -f $K/frappe_docker/overrides/compose.redis.yaml -f $K/frappe_docker/overrides/compose.noproxy.yaml "$@"; }
T=$(cat /root/coolify-api-token.txt); API=http://127.0.0.1:8000/api/v1
H=(-H "Authorization: Bearer $T" -H "Content-Type: application/json")
SERVER=$(curl -s "${H[@]}" $API/servers | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["uuid"])')
PROJ=$(curl -s "${H[@]}" $API/projects | python3 -c 'import json,sys; print([p for p in json.load(sys.stdin) if p["name"]=="Gulfotel"][0]["uuid"])')
ping_ok(){ [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -H 'Host: pms.gulfotel.online' http://127.0.0.1:8080/api/method/ping)" = 200 ]; }

log "caddy upstream: $(grep -n 'reverse_proxy.*8080' /etc/caddy/Caddyfile | head -3 | tr '\n' ' ')"
log "backup (bench backup --with-files)"
C exec -T backend bench --site all backup --with-files || { log "BACKUP FAILED - nothing changed"; exit 1; }

RUNNING=$(docker inspect -f '{{.Image}}' kamra-backend-1)
docker tag "$RUNNING" wifada/pms:current
docker tag "$RUNNING" wifada/pms:previous
log "current image tagged"

umask 077
C config --format json > /root/wifada-rendered.json || { log "render failed"; exit 1; }
python3 - <<'PY' || { log "convert failed"; exit 1; }
import json, yaml
c = json.load(open("/root/wifada-rendered.json"))
c.pop("name", None); c.pop("networks", None)
# `docker compose config` already writes literal dollars as $$, so no extra escaping here.
for n, s in c["services"].items():
    s.pop("networks", None); s.pop("container_name", None)
    if str(s.get("image", "")).startswith("ghcr.io/dubaiincairo/wifada-pms"):
        s["image"] = "wifada/pms:current"; s["pull_policy"] = "never"
    else:
        s["pull_policy"] = "missing"
    if n == "frontend":
        s["ports"] = ["127.0.0.1:8080:8080"]
    elif "ports" in s:
        s.pop("ports")
c["volumes"] = {k: {"external": True, "name": v.get("name", "kamra_" + k)} for k, v in c.get("volumes", {}).items()}
open("/opt/kamra/coolify-compose.yml", "w").write(yaml.safe_dump(c, sort_keys=False, width=1000))
print("volumes:", " ".join(v["name"] for v in c["volumes"].values()))
PY
for v in $(python3 -c 'import yaml; print(" ".join(v["name"] for v in yaml.safe_load(open("/opt/kamra/coolify-compose.yml"))["volumes"].values()))'); do
  docker volume inspect "$v" >/dev/null 2>&1 || { log "volume $v missing - stopping, nothing changed"; exit 1; }
done
log "compose ready, volumes exist"

SVC=$(cat /root/coolify-wifada-uuid 2>/dev/null)
if [ -z "$SVC" ]; then
  BODY=$(python3 - "$PROJ" "$SERVER" <<'PY'
import base64, json, sys
print(json.dumps({"project_uuid": sys.argv[1], "server_uuid": sys.argv[2], "environment_name": "production",
  "name": "wifada (pms.gulfotel.online)", "description": "Wifada hotel PMS",
  "docker_compose_raw": base64.b64encode(open("/opt/kamra/coolify-compose.yml","rb").read()).decode(),
  "instant_deploy": False}))
PY
)
  R=$(curl -s "${H[@]}" -X POST $API/services -d "$BODY")
  SVC=$(echo "$R" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("uuid",""))')
  [ -n "$SVC" ] || { log "create failed: $(echo "$R" | head -c 400)"; exit 1; }
  echo "$SVC" > /root/coolify-wifada-uuid
else
  # Service exists from an earlier run: replace its compose with the fresh one.
  BODY=$(python3 -c 'import base64,json; print(json.dumps({"docker_compose_raw": base64.b64encode(open("/opt/kamra/coolify-compose.yml","rb").read()).decode()}))')
  R=$(curl -s -o /tmp/coolify-patch.out -w '%{http_code}' "${H[@]}" -X PATCH $API/services/$SVC -d "$BODY")
  case "$R" in 2*) ;; *) log "compose update failed ($R): $(head -c 400 /tmp/coolify-patch.out)"; exit 1;; esac
fi
log "service $SVC"

log "switch: stop old stack, start Coolify service"
C down
curl -s "${H[@]}" -X POST $API/services/$SVC/start; echo
ok=""
for i in $(seq 1 90); do ping_ok && { ok=1; break; }; sleep 5; done
if [ -n "$ok" ]; then
  b=$(docker ps -q -f "name=backend-$SVC" | head -1)
  docker exec "$b" bench --site all migrate >/dev/null && docker exec "$b" bench --site all clear-cache
  log "WIFADA OK under Coolify (public: $(curl -s -o /dev/null -w '%{http_code}' https://pms.gulfotel.online/pms))"
  docker ps --format '{{.Names}} {{.Image}} {{.Status}}' | grep -i "$SVC"
else
  log "WIFADA NOT ANSWERING -> rollback"
  docker ps -a --format '{{.Names}} {{.Status}}' | grep -i "$SVC"
  curl -s "${H[@]}" -X POST $API/services/$SVC/stop; echo
  sleep 20
  C up -d
  log "old stack restarted"
fi
