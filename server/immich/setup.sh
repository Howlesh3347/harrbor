#!/bin/bash
# Prepares the server for Immich. Run once, before installing it from the App
# store. Safe to run again.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
RUNTIPI=/opt/harrbor/runtipi

sudo install -d /opt/harrbor/immich/{upload,thumbs,encoded-video,profile}
sudo install -d -o ubuntu -g ubuntu /var/cache/rclone-immich
# Immich's folder: links to Drive, and places for the folders on this server.
sudo install -d /opt/harrbor/immich/root/{upload,thumbs,encoded-video,profile}
sudo ln -sfn /drive/library /opt/harrbor/immich/root/library
sudo ln -sfn /drive/backups /opt/harrbor/immich/root/backups
# The Compare button in Immich's viewer.
sudo install -d /opt/harrbor/immich/web
sudo install -m 644 "$HERE"/web/* /opt/harrbor/immich/web/
mountpoint -q /mnt/immich || sudo install -d -o ubuntu -g ubuntu /mnt/immich
rclone --config=/home/ubuntu/.config/rclone/rclone.conf mkdir gdrive-crypt:Personal-Harrbor/Immich
sudo install -m 644 "$HERE/rclone-immich.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now rclone-immich.service
sudo install -d "$RUNTIPI/user-config/migrated/immich"
sudo install -m 644 "$HERE/../runtipi/user-config/migrated/immich/docker-compose.yml" "$RUNTIPI/user-config/migrated/immich/"
mountpoint /mnt/immich
