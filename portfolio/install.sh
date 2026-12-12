#!/bin/bash
# Build and start Harrbor Portfolio Companion container (paired with Wealthfolio).
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DATA_DIR="/var/lib/server-kit/portfolio"

mkdir -p "$DATA_DIR"
chmod 750 "$DATA_DIR"
if [ ! -f "$DATA_DIR/.env" ]; then
  install -m 600 "$HERE/.env.example" "$DATA_DIR/.env"
else
  chmod 600 "$DATA_DIR/.env"
fi

mkdir -p /opt/umbrel/data/app-data/wealthfolio/data
docker build -t harrbor-portfolio:local "$HERE"
docker compose -f "$HERE/docker-compose.yml" --env-file "$DATA_DIR/.env" up -d
