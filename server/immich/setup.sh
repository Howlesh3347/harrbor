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
# What Harrbor adds to Immich. The switches are only made once.
sudo install -d /opt/harrbor/immich/web /opt/harrbor/immich/features
sudo install -m 644 "$HERE"/web/* /opt/harrbor/immich/web/
[ -s /opt/harrbor/immich/web/features.json ] || printf '%-1024s' '{"off": []}' | sudo tee /opt/harrbor/immich/web/features.json >/dev/null
sudo rm -rf /opt/harrbor/immich/features/files
sudo cp -r "$HERE"/features/* /opt/harrbor/immich/features/
sudo install -m 644 "$HERE"/features/harrbor-immich-web.* /etc/systemd/system/
mountpoint -q /mnt/immich || sudo install -d -o ubuntu -g ubuntu /mnt/immich
rclone --config=/home/ubuntu/.config/rclone/rclone.conf mkdir gdrive-crypt:Personal-Harrbor/Immich
sudo install -m 644 "$HERE/rclone-immich.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now rclone-immich.service harrbor-immich-web.timer
sudo install -d "$RUNTIPI/user-config/migrated/immich"
sudo install -m 644 "$HERE/../runtipi/user-config/migrated/immich/docker-compose.yml" "$RUNTIPI/user-config/migrated/immich/"
mountpoint /mnt/immich
