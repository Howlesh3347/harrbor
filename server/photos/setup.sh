#!/bin/bash
# Prepares the server for Photos: the folder on Drive and the folders of the
# worker. Run before harrbor-api is started. Safe to run again.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
CONF=/home/ubuntu/.config/rclone/rclone.conf
DRIVE=gdrive-crypt:Personal-Harrbor/Photos

sudo install -d -o ubuntu -g ubuntu /var/cache/rclone-photos /mnt/harrbor-photos
mountpoint -q /mnt/harrbor-photos/library || sudo install -d -o ubuntu -g ubuntu /mnt/harrbor-photos/library
rclone --config="$CONF" mkdir "$DRIVE"
# Harrbor only writes where it finds this, so never beside a missing Drive.
[ -n "$(rclone --config="$CONF" lsf "$DRIVE" --include /.harrbor-photos)" ] || rclone --config="$CONF" touch "$DRIVE/.harrbor-photos"
sudo install -m 644 "$HERE/rclone-photos.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now rclone-photos.service
sudo install -d /opt/harrbor/harrbor-api/worker
sudo install -d -m 700 /opt/harrbor/harrbor-api/data/worker
mountpoint /mnt/harrbor-photos/library
test -f /mnt/harrbor-photos/library/.harrbor-photos
