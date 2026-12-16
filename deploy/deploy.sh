#!/usr/bin/env bash
# Blue-green deploy on one Docker host.
#   kanban-edge  : nginx reverse proxy, the only thing published on the public port
#   kanban-blue / kanban-green : app containers, one active at a time
# Traffic moves to the new container ONLY after it is healthy. On any failure the
# old container keeps serving (= automatic rollback).
set -euo pipefail

IMAGE="${1:?usage: deploy.sh <image:tag>}"
STATE_DIR="${STATE_DIR:-/opt/kanban-deploy}"
NET="kanban-net"
APP_PORT=8080
PUBLIC_PORT="${PUBLIC_PORT:-80}"
APP_MEM="${APP_MEM:-128m}"
APP_CPUS="${APP_CPUS:-0.5}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-60}"
SIMULATE_FAILURE="${SIMULATE_FAILURE:-false}"
EDGE_IMAGE="nginxinc/nginx-unprivileged:1.27-alpine"

log() { echo "[deploy] $(date -u +%H:%M:%SZ) $*"; }

mkdir -p "$STATE_DIR/edge"
docker network inspect "$NET" >/dev/null 2>&1 || docker network create "$NET" >/dev/null

ACTIVE="$(cat "$STATE_DIR/active" 2>/dev/null || echo none)"
if [ "$ACTIVE" = "blue" ]; then NEW=green; else NEW=blue; fi
NEW_NAME="kanban-$NEW"
OLD_NAME="kanban-$ACTIVE"
log "active=$ACTIVE new=$NEW image=$IMAGE"

write_edge_conf() {   # $1 = upstream container name
  cat > "$STATE_DIR/edge/default.conf" <<CONF
server {
    listen 8080;
    server_tokens off;
    add_header X-Served-By $1 always;
    location / {
        proxy_pass http://$1:$APP_PORT;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
}
CONF
  chmod 644 "$STATE_DIR/edge/default.conf"
}

reload_edge() {
  docker exec kanban-edge nginx -t
  docker exec kanban-edge nginx -s reload
}

abort() {
  log "FAILED: $*"
  docker logs --tail 30 "$NEW_NAME" 2>&1 || true
  docker rm -f "$NEW_NAME" >/dev/null 2>&1 || true
  if [ "$ACTIVE" != "none" ]; then
    log "ROLLBACK: traffic stays on $OLD_NAME"
    write_edge_conf "$OLD_NAME"
    reload_edge || true
  fi
  exit 1
}

# 1. Pull the exact pushed tag (proves the registry copy works)
log "pulling $IMAGE"
docker pull "$IMAGE"

# 2. Start the new colour next to the old one
docker rm -f "$NEW_NAME" >/dev/null 2>&1 || true
HEALTH_OPTS=()
if [ "$SIMULATE_FAILURE" = "true" ]; then
  log "SIMULATE_FAILURE=true -> forcing unhealthy HEALTHCHECK"
  HEALTH_OPTS=(--health-cmd "exit 1" --health-interval 3s --health-retries 2 --health-start-period 1s)
fi
docker run -d --name "$NEW_NAME" --network "$NET" \
  --restart unless-stopped \
  --memory "$APP_MEM" --memory-swap "$APP_MEM" --cpus "$APP_CPUS" --pids-limit 100 \
  --cap-drop ALL --security-opt no-new-privileges \
  "${HEALTH_OPTS[@]}" \
  "$IMAGE" >/dev/null

# 3. Wait for Docker HEALTHCHECK = healthy
log "waiting for $NEW_NAME to become healthy (max ${HEALTH_TIMEOUT}s)"
deadline=$((SECONDS + HEALTH_TIMEOUT))
while true; do
  status="$(docker inspect -f '{{.State.Health.Status}}' "$NEW_NAME" 2>/dev/null || echo missing)"
  log "health=$status"
  [ "$status" = "healthy" ] && break
  [ "$status" = "unhealthy" ] && abort "container reported unhealthy"
  [ "$status" = "missing" ]   && abort "container disappeared"
  [ "$SECONDS" -ge "$deadline" ] && abort "health timeout"
  sleep 2
done

# 4. Functional check against the new container directly (before any traffic moves)
body="$(docker exec "$NEW_NAME" wget -qO- "http://127.0.0.1:$APP_PORT/" || true)"
grep -q 'id="root"' <<<"$body" || abort "app HTML did not contain expected root element"

# 5. Switch traffic
write_edge_conf "$NEW_NAME"
if [ "$(docker inspect -f '{{.State.Running}}' kanban-edge 2>/dev/null || echo false)" = "true" ]; then
  reload_edge || abort "edge reload failed"
else
  docker rm -f kanban-edge >/dev/null 2>&1 || true
  docker run -d --name kanban-edge --network "$NET" --restart unless-stopped \
    -p "$PUBLIC_PORT:8080" -v "$STATE_DIR/edge:/etc/nginx/conf.d:ro" \
    --memory 64m --memory-swap 64m --cpus 0.25 --cap-drop ALL --security-opt no-new-privileges \
    "$EDGE_IMAGE" >/dev/null
fi

# 6. Verify through the public port
ok=false
for _ in 1 2 3 4 5 6 7 8 9 10; do
  resp="$(curl -fsS --max-time 3 "http://127.0.0.1:$PUBLIC_PORT/" || true)"
  if grep -q 'id="root"' <<<"$resp"; then ok=true; break; fi
  sleep 2
done
[ "$ok" = "true" ] || abort "public endpoint check failed after switch"

# 7. Commit: record state, retire the old colour
echo "$NEW" > "$STATE_DIR/active"
echo "$IMAGE" > "$STATE_DIR/current_image"
if [ "$ACTIVE" != "none" ]; then
  sleep 5   # let in-flight requests drain
  docker rm -f "$OLD_NAME" >/dev/null 2>&1 || true
fi
log "SUCCESS: $IMAGE live on $NEW_NAME"
