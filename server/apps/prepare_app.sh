#!/usr/bin/env bash
# Makes the data folder and secret key of an app, once, on the server.
# Usage: prepare_app.sh <app>. The key is never printed or copied elsewhere.
set -euo pipefail
[[ "${1:-}" =~ ^[a-z0-9-]+$ ]] || { echo "Usage: $0 <app>" >&2; exit 1; }
dir="${RUNTIPI_ROOT:-/opt/harrbor/runtipi}/app-data/_user/$1/data"
sudo install -d -o 1000 -g 1000 -m 750 "$dir"
if ! sudo test -s "$dir/secret.key"; then
  openssl rand -base64 32 | sudo install -o 1000 -g 1000 -m 400 /dev/stdin "$dir/secret.key"
  echo "Key made for $1."
else
  echo "$1 already has its key."
fi
