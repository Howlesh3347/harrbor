#!/bin/bash
# Builds Harrbor-Setup-<version>.exe (kit 2.27): the Server Kit plus start.ps1 in one Windows file.
#   bash setup-windows/build.sh [output folder]      (default: /opt/server-kit-builds)
# Runs NSIS in the harrbor-builder image (Studio > Apps builds that image the first time it builds Harrbor).
# The kit that goes in is this kit folder, without anything a server made in it (cloudflare-ready, studio-data,
# saved-settings.conf) and never anything from /root/.server-kit (secrets stay on their server).
set -euo pipefail
KIT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
OUT="${1:-/opt/server-kit-builds}"
VERSION="$(sed -n 's/^KIT_VERSION="\([0-9.]*\).*/\1/p' "$KIT/setup.sh" | head -1)"
[ -n "$VERSION" ] || { echo "no KIT_VERSION in setup.sh" >&2; exit 1; }
IMAGE="${HARRBOR_BUILDER:-harrbor-builder}"
docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "The $IMAGE image is missing: build the Harrbor apps once in Studio > Apps first." >&2; exit 2; }

W=$(mktemp -d /tmp/harrbor-setup-build.XXXXXX); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/kit" "$OUT"
(cd "$KIT/.." && tar --exclude='*/__pycache__' --exclude='server-kit/.git' --exclude='server-kit/cloudflare-ready' --exclude='server-kit/studio-data' \
   --exclude='server-kit/saved-settings.conf' --exclude='server-kit/setup-windows/out' -czf "$W/kit.tgz" "$(basename "$KIT")")
# the folder must be called server-kit inside the archive (start.ps1 moves server-kit into place)
if [ "$(basename "$KIT")" != server-kit ]; then
  mkdir -p "$W/re" && tar -xzf "$W/kit.tgz" -C "$W/re" && mv "$W/re/$(basename "$KIT")" "$W/re/server-kit" && tar -czf "$W/kit.tgz" -C "$W/re" server-kit
fi
base64 -w 76 "$W/kit.tgz" > "$W/kit.b64"
cp "$KIT/setup-windows/start.ps1" "$W/"
sed -i 's/\r\?$/\r/' "$W/start.ps1"                  # Windows line endings for PowerShell 5.1
OUTFILE="Harrbor-Setup-$VERSION.exe"
IFS=. read -r a b c _ <<<"$VERSION.0.0"
sed -e "s/@VERSION@/$VERSION/" -e "s/@OUT@/$OUTFILE/" -e "s/@VI_VERSION@/${a:-0}.${b:-0}.${c:-0}.0/" "$KIT/setup-windows/setup.nsi" > "$W/setup.nsi"
if [ -f "$KIT/harrbor/icons/harrbor.ico" ]; then cp "$KIT/harrbor/icons/harrbor.ico" "$W/"
else docker run --rm -v "$W:/w" -v "$KIT/harrbor:/h:ro" "$IMAGE" sh -c 'rsvg-convert -w 256 -h 256 /h/icon.svg -o /w/i.png && icotool -c -o /w/harrbor.ico /w/i.png'; fi
docker run --rm -v "$W:/w" -w /w "$IMAGE" makensis -V2 setup.nsi
install -m 644 "$W/$OUTFILE" "$OUT/$OUTFILE"
echo "$OUT/$OUTFILE ($(du -h "$OUT/$OUTFILE" | cut -f1))"
