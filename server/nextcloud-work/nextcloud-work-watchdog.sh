#!/usr/bin/env bash
URL="http://127.0.0.1:8081/status.php"
if curl -fsS --max-time 6 "$URL" >/dev/null 2>&1; then
  exit 0
fi
sleep 5
if curl -fsS --max-time 6 "$URL" >/dev/null 2>&1; then
  exit 0
fi
echo "$(date -u '+%Y-%m-%dT%H:%M:%SZ') status.php failed twice, restarting harrbor-nextcloud-work" >> /var/log/nextcloud-work-watchdog.log
docker restart harrbor-nextcloud-work >/dev/null 2>&1 || true
