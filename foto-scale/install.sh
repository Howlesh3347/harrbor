#!/bin/bash
# Build and deploy Foto Scale (Send-to-Immich + Gigapixel Upscale Queue) over the Umbrel Foto Scale container.
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
APP_DIR="/opt/umbrel/data/app-data/howlesh-foto-scale"
COMPOSE="$APP_DIR/docker-compose.yml"
UMB_COMPOSE="$APP_DIR/docker-compose.umbreld.yml"
IMAGE="harrbor-foto-scale:local"

if [ ! -f "$COMPOSE" ]; then
  echo "Foto Scale app is not installed under $APP_DIR" >&2
  exit 2
fi

docker build -t "$IMAGE" "$HERE"

python3 - "$IMAGE" "$COMPOSE" "$UMB_COMPOSE" <<'PY'
import os, re, sys
img = sys.argv[1]
for p in sys.argv[2:]:
    if not os.path.isfile(p):
        continue
    s = open(p, encoding="utf-8").read()
    new = re.sub(r'(?m)^(\s*image:\s*).*$', r'\g<1>' + img, s, count=1)
    if new != s:
        open(p, "w", encoding="utf-8").write(new)
PY

if [ -f "$UMB_COMPOSE" ]; then
  (cd "$APP_DIR" && APP_DATA_DIR="$APP_DIR" docker compose -p howlesh-foto-scale -f "$UMB_COMPOSE" up -d web)
  docker network connect umbrel_main_network howlesh-foto-scale_web_1 2>/dev/null || true
else
  (cd "$APP_DIR" && APP_DATA_DIR="$APP_DIR" docker compose -p howlesh-foto-scale up -d web)
fi
