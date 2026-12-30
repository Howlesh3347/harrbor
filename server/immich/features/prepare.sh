#!/bin/bash
# Puts Harrbor's features into a copy of Immich's web app.
#   prepare.sh <version> <folder>      e.g. prepare.sh v3.4.3 /tmp/immich
set -euo pipefail
VERSION=$1 OUT=$2 HERE=$(cd "$(dirname "$0")" && pwd)
[ -e "$OUT" ] && { echo "$OUT already exists" >&2; exit 1; }
git -c advice.detachedHead=false clone -q --depth 1 -b "$VERSION" --filter=blob:none --sparse https://github.com/immich-app/immich "$OUT"
cd "$OUT"
git sparse-checkout set web packages i18n open-api server/src
git apply --check "$HERE/web.patch" || { echo "The changes do not fit Immich $VERSION." >&2; exit 2; }
git apply "$HERE/web.patch"
cp -r "$HERE/files/." .
echo "Ready: Immich $VERSION in $OUT"
