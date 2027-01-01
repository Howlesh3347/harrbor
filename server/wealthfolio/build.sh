#!/bin/bash
# Builds Wealthfolio with Harrbor's features, on this server, for this server.
#   build.sh <version> <revision>      e.g. build.sh 3.14.1 1
# The image stays here: it is a changed copy, so it is not published anywhere.
# Limited to one and a half processors and 6 GB, so other services keep working.
# HARRBOR_BUILD_CPUS gives it more, on a server that does nothing else yet.
set -euo pipefail
VERSION=$1 REVISION=$2 HERE=$(cd "$(dirname "$0")" && pwd)
IMAGE="harrbor/wealthfolio:$VERSION-h$REVISION"
WORK=$(mktemp -d)
trap 'docker rm -f harrbor-wf-check >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
"$HERE/prepare.sh" "$VERSION" "$WORK/source"

docker buildx inspect harrbor >/dev/null 2>&1 || docker buildx create --name harrbor \
  --driver docker-container --driver-opt memory=6g --driver-opt cpu-period=100000 --driver-opt "cpu-quota=$(awk -v n="${HARRBOR_BUILD_CPUS:-1.5}" 'BEGIN {print int(n * 100000)}')"
docker buildx build --builder harrbor --load -t "$IMAGE" "$WORK/source"

# It has to start and answer before anything uses it.
docker run -d --name harrbor-wf-check -e WF_LISTEN_ADDR=0.0.0.0:8088 -e WF_AUTH_REQUIRED=false \
  -e WF_CORS_ALLOW_ORIGINS=http://localhost -e WF_SECRET_KEY="$(head -c 32 /dev/urandom | base64)" "$IMAGE" >/dev/null
for _ in $(seq 30); do
  if docker exec harrbor-wf-check wget -qO- http://127.0.0.1:8088/api/v1/harrbor/features 2>/dev/null | grep -q '"dip_alerts"'; then
    docker buildx stop harrbor
    echo "Built $IMAGE"
    exit 0
  fi
  sleep 1
done
docker logs --tail 20 harrbor-wf-check >&2
docker rmi "$IMAGE" >/dev/null
echo "$IMAGE does not start, so it was removed" >&2
exit 1
