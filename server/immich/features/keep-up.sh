#!/bin/bash
# After an update of Immich: builds the features for the new version once, and
# starts Immich again with them. Until then Immich runs as it comes.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd) OUT=/opt/harrbor/immich/web APP=immich_migrated-immich-1
version=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$APP" | sed -n 's/^IMMICH_SOURCE_REF=//p')
[ -n "$version" ] && [ ! -d "$OUT/www-$version" ] || exit 0
# One that did not work is tried again after a week, or when the changes are new.
tried="$OUT/tried-$version-$(cat "$HERE/web.patch" "$HERE"/files/web/src/lib/harrbor/* | sha256sum | cut -c1-12)"
[ -n "$(find "$tried" -mtime -7 2>/dev/null)" ] && exit 0
sudo touch "$tried"
"$HERE/build.sh" "$version"
sudo rm -f "$OUT"/tried-*
# Only the running version and nothing older stays.
for old in "$OUT"/www-v*; do [ "$old" = "$OUT/www-$version" ] || sudo rm -rf "$old"; done
docker restart "$APP" >/dev/null
