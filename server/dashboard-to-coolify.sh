#!/bin/bash
# Move the Gulfotel dashboard (app.gulfotel.online) under Coolify management.
# Same image, same three data volumes, same port 127.0.0.1:3000 -> Caddy unchanged.
# The image runs from a local tag (gulfotel/dashboard:current) that gulfotel-autodeploy.sh
# moves forward, so a bad release can be rolled back by moving the tag back.
# Rolls back to the old compose stack if the new one does not answer.
set -u
exec > /var/log/coolify-dashboard.log 2>&1
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
T=$(cat /root/coolify-api-token.txt); API=http://127.0.0.1:8000/api/v1
H=(-H "Authorization: Bearer $T" -H "Content-Type: application/json")
SERVER=$(curl -s "${H[@]}" $API/servers | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["uuid"])')
PROJ=$(curl -s "${H[@]}" $API/projects | python3 -c 'import json,sys; print([p for p in json.load(sys.stdin) if p["name"]=="Gulfotel"][0]["uuid"])')
D=/opt/gulfotel-dashboard

RUNNING=$(docker inspect -f '{{.Image}}' gulfotel-gulfotel-rails-1)
docker tag "$RUNNING" gulfotel/dashboard:current
docker tag "$RUNNING" gulfotel/dashboard:previous
log "current image tagged"

KEYS=$(grep -oE '^[A-Z_][A-Z0-9_]*' $D/.env | grep -v -E '^(CHATWOOT_IMAGE|CHATWOOT_VERSION)$')
ENVLIST=$(for k in $KEYS; do printf '      - %s=${%s}\n' "$k" "$k"; done)
cat > $D/coolify-compose.yml <<YML
services:
  gulfotel-rails:
    image: gulfotel/dashboard:current
    pull_policy: never
    entrypoint: docker/entrypoints/rails.sh
    command: ['bundle', 'exec', 'rails', 's', '-p', '3000', '-b', '0.0.0.0']
    ports: ["127.0.0.1:3000:3000"]
    environment:
$ENVLIST
    volumes: [storage_data:/app/storage]
    depends_on: [gulfotel-postgres, gulfotel-redis]
    extra_hosts: ["hub.2.chatwoot.com:127.0.0.1"]
    mem_limit: 1g
  gulfotel-sidekiq:
    image: gulfotel/dashboard:current
    pull_policy: never
    command: ['bundle', 'exec', 'sidekiq', '-C', 'config/sidekiq.yml']
    environment:
$ENVLIST
    volumes: [storage_data:/app/storage]
    depends_on: [gulfotel-postgres, gulfotel-redis]
    extra_hosts: ["hub.2.chatwoot.com:127.0.0.1"]
    mem_limit: 800m
  gulfotel-postgres:
    image: pgvector/pgvector:pg16
    environment:
      - POSTGRES_DB=chatwoot
      - POSTGRES_USER=postgres
      - POSTGRES_PASSWORD=\${POSTGRES_PASSWORD}
    volumes: [postgres_data:/var/lib/postgresql/data]
    mem_limit: 512m
  gulfotel-redis:
    image: redis:alpine
    environment:
      - REDIS_PASSWORD=\${REDIS_PASSWORD}
    command: ["sh", "-c", "exec redis-server --requirepass \"\$\$REDIS_PASSWORD\" --maxmemory 96mb --maxmemory-policy noeviction --save 60 1"]
    volumes: [redis_data:/data]
    mem_limit: 128m
volumes:
  storage_data: {external: true, name: gulfotel_storage_data}
  postgres_data: {external: true, name: gulfotel_postgres_data}
  redis_data: {external: true, name: gulfotel_redis_data}
YML

SVC=$(cat /root/coolify-dashboard-uuid 2>/dev/null)
if [ -z "$SVC" ]; then
  BODY=$(python3 - "$PROJ" "$SERVER" <<'PY'
import base64, json, sys
print(json.dumps({"project_uuid": sys.argv[1], "server_uuid": sys.argv[2], "environment_name": "production",
  "name": "dashboard (app.gulfotel.online)", "description": "Customer conversations dashboard",
  "docker_compose_raw": base64.b64encode(open("/opt/gulfotel-dashboard/coolify-compose.yml","rb").read()).decode(),
  "instant_deploy": False}))
PY
)
  R=$(curl -s "${H[@]}" -X POST $API/services -d "$BODY")
  SVC=$(echo "$R" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("uuid",""))')
  [ -n "$SVC" ] || { log "create failed: $(echo "$R" | head -c 400)"; exit 1; }
  echo "$SVC" > /root/coolify-dashboard-uuid
fi
log "service $SVC"

python3 - "$SVC" <<'PY'
import json, sys, urllib.request
tok = open("/root/coolify-api-token.txt").read().strip()
env = {}
for line in open("/opt/gulfotel-dashboard/.env"):
    line = line.rstrip("\n")
    if line.strip() and not line.startswith("#") and "=" in line:
        k, v = line.split("=", 1); env[k.strip()] = v
for k in ("CHATWOOT_IMAGE", "CHATWOOT_VERSION"):
    env.pop(k, None)
data = json.dumps({"data": [{"key": k, "value": v, "is_preview": False} for k, v in env.items()]}).encode()
req = urllib.request.Request(f"http://127.0.0.1:8000/api/v1/services/{sys.argv[1]}/envs/bulk", data=data, method="PATCH",
      headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json"})
print("envs:", urllib.request.urlopen(req).status, len(env))
PY

log "switch: stop old stack, start Coolify service"
cd $D && docker compose down
curl -s "${H[@]}" -X POST $API/services/$SVC/start; echo
ok=""
for i in $(seq 1 60); do
  c=$(curl -s -o /dev/null -w '%{http_code}' -H 'X-Forwarded-Proto: https' http://127.0.0.1:3000/api)
  [ "$c" = 200 ] && { ok=1; break; }
  sleep 5
done
if [ -n "$ok" ]; then
  log "DASHBOARD OK under Coolify"
  docker ps --format '{{.Names}} {{.Image}} {{.Status}}' | grep -i "$SVC"
else
  log "DASHBOARD NOT ANSWERING -> rollback"
  curl -s "${H[@]}" -X POST $API/services/$SVC/stop; echo
  sleep 15
  cd $D && docker compose up -d
  log "old stack restarted"
fi
