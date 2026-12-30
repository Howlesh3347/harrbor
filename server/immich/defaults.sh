#!/bin/bash
# Harrbor's starting settings for a new Immich. All stay editable in Immich
# under Administration > Settings. Does nothing once settings were saved there.
#   defaults.sh [server container] [database container]
set -euo pipefail
APP=${1:-immich_migrated-immich-1} DB=${2:-immich_migrated-immich-db-1}
# Folders by year and month, so the originals make sense without Immich too.
# Updates come through Harrbor. One thumbnail at a time: two pictures of 100
# megapixels together filled 4 GB of memory, and Immich was stopped for it.
SETTINGS='{"storageTemplate":{"enabled":true,"template":"{{y}}/{{MM}}/{{filename}}"},
  "newVersionCheck":{"enabled":false},"job":{"thumbnailGeneration":{"concurrency":1}}}'
docker exec "$DB" psql -U tipi -d immich -v ON_ERROR_STOP=1 -c \
  "INSERT INTO system_metadata (key, value) VALUES ('system-config', '$SETTINGS') ON CONFLICT (key) DO NOTHING"
docker restart "$APP" >/dev/null
