#!/bin/bash
# Builds Immich's web app with Harrbor's features, on this server.
#   build.sh <version>      e.g. build.sh v3.4.3
# The result is www-<version> beside add.sh, which puts it in place when Immich
# of that version starts. Limited to one and a half processors and 5 GB.
set -euo pipefail
VERSION=$1 HERE=$(cd "$(dirname "$0")" && pwd) OUT=${OUT:-/opt/harrbor/immich/web}
[[ $VERSION =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Not a version: $VERSION" >&2; exit 1; }
WORK=$(mktemp -d)
trap 'docker rm -f harrbor-immich-web >/dev/null 2>&1 || true; sudo rm -rf "$WORK"' EXIT
"$HERE/prepare.sh" "$VERSION" "$WORK/source"
docker run --rm --name harrbor-immich-web --cpus 1.5 --memory 5g -v "$WORK/source:/app" -w /app \
  -e CI=true -e NODE_OPTIONS=--max-old-space-size=4096 node:24-slim sh -euc '
  npm install -g "$(node -p "require(\"./package.json\").packageManager.split(\"+\")[0]")" >/dev/null
  pnpm install --frozen-lockfile --ignore-scripts --filter immich-web... >/dev/null
  pnpm --filter @immich/sdk build
  pnpm --filter immich-web build | tail -1'
test -s "$WORK/source/web/build/index.html"
grep -rqs harrbor-features "$WORK/source/web/build/_app"
sudo rm -rf "$OUT/www-new" && sudo cp -r "$WORK/source/web/build" "$OUT/www-new"
sudo rm -rf "$OUT/www-$VERSION" && sudo mv "$OUT/www-new" "$OUT/www-$VERSION"
echo "Built Immich $VERSION with Harrbor's features"
