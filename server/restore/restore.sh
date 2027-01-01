#!/usr/bin/env bash
# Puts the whole setup back on a new server from the nightly backup: the team's
# Nextcloud with Strata, Harrbor's server part with Files and Photos, and the
# server apps. It asks for what only the owner knows and does the rest.
#
#   sudo bash restore.sh
#
# Run it again after a problem: finished steps are skipped. Passwords are never
# written to the log or kept by this script.
set -euo pipefail
umask 022

STATE=/var/lib/harrbor-restore
LOG=/var/log/harrbor-restore.log
STAGE=/opt/.harrbor-restore
HOME_DIR=/opt/harrbor
NC=$HOME_DIR/nextcloud-work
API=$HOME_DIR/harrbor-api
TIPI=$HOME_DIR/runtipi
DB=$STAGE/var/tmp/harrbor-backup-stage
REPO_URL=https://github.com/Howlesh3347/harrbor
# HR_... values are for the automatic test.
TEAM_ADDRESS=${HR_TEAM_ADDRESS:-https://urbanscape.space}
HARRBOR_ADDRESS=${HR_HARRBOR_ADDRESS:-https://api.harrbor.com}
DIRECT_NAMES=(api.harrbor.com wealthfolio.harrbor.com)
TRIAL_DONE=10  # how this script ends after a trial, for the Windows starter

say() { printf '%s\n' "$*"; }
title() { printf '\n\033[1m%s\033[0m\n' "$*"; }
stop() { printf '\n\033[31m%s\033[0m\n' "$*"; exit 1; }
done_before() { [ -e "$STATE/done/$1" ]; }
is_trial() { [ "$(cat "$STATE/mode")" = trial ]; }
same_processor() { [ "$(cat "$STATE/backup-processor")" = "$(uname -m)" ]; }

# ---------------------------------------------------------------- questions ---

ask() { # variable, question, default
  local answer=""
  [ -n "${!1:-}" ] && return
  read -r -p "$2 " answer </dev/tty
  printf -v "$1" '%s' "${answer:-${3:-}}"
}

ask_secret() { # variable, question
  local answer=""
  while [ -z "$answer" ]; do
    read -r -s -p "$2 " answer </dev/tty
    echo
  done
  printf -v "$1" '%s' "$answer"
}

check_server() {
  [ "$(id -u)" = 0 ] || stop "Start it with sudo: sudo bash restore.sh"
  [ -d /run/systemd/system ] || stop "This needs a full Ubuntu server."
  if [ ! -d "$STATE" ]; then
    # Never on top of something that is in use.
    [ ! -e "$HOME_DIR" ] || stop "This server already has Harrbor on it. Nothing was changed."
    if command -v docker >/dev/null && [ -n "$(docker ps -aq 2>/dev/null)" ]; then
      stop "This server already runs other programs. Reinstall it with Ubuntu 24.04 first. Nothing was changed."
    fi
    grep -q '^VERSION_ID="24.04"' /etc/os-release || stop "This needs Ubuntu 24.04. Nothing was changed."
    local free memory
    free=$(df --output=avail -BG / | tail -1 | tr -dc 0-9)
    memory=$(awk '/MemTotal/ {print int($2 / 1048576 + 0.5)}' /proc/meminfo)
    [ "$free" -ge "${HR_LEAST_DISK:-40}" ] || stop "This server has $free GB free. At least 40 GB is needed. Nothing was changed."
    [ "$memory" -ge 7 ] || stop "This server has $memory GB of memory. At least 8 GB is needed. Nothing was changed."
  fi
  install -d -m 700 "$STATE" "$STATE/done"
  touch "$LOG"
  chmod 600 "$LOG"
}

choose_mode() {
  if [ ! -s "$STATE/mode" ]; then
    title "What is this for?"
    say "  1  A trial. A separate copy to look at. It does not touch your Google Drive,"
    say "     your web addresses or your backup."
    say "  2  The real thing. The old server is gone or off, and this one takes over."
    while :; do
      ask HR_MODE "Type 1 or 2:"
      case "$HR_MODE" in
        1) echo trial >"$STATE/mode"; break ;;
        2) echo real >"$STATE/mode"; break ;;
        *) HR_MODE="" ;;
      esac
    done
  fi
  if is_trial; then say "This is a trial."; else say "This server takes over for real."; fi
}

# Two servers writing to the same Drive and answering at the same address would
# mix up the team's files.
old_server_answers() {
  grep -q '"installed":true' <<<"$(curl -fsS --max-time 10 "$TEAM_ADDRESS/status.php" 2>/dev/null)" && return 0
  curl -fsS --max-time 10 "$HARRBOR_ADDRESS/health" >/dev/null 2>&1
}

check_old_server_off() {
  is_trial && return
  done_before addresses && return
  while old_server_answers; do
    title "The old server is still online"
    say "Turn it off first. Both servers would change the same files."
    read -r -p "Press Enter when it is off: " </dev/tty
  done
}

storage_options() {
  RESTIC_OPTIONS=()
  if [[ "$RESTIC_REPOSITORY" == sftp:* ]]; then
    RESTIC_OPTIONS=(-o "sftp.args=-i $STATE/key -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$STATE/known_hosts")
  fi
  # A trial only reads, and leaves no lock behind in the real backup.
  if is_trial; then RESTIC_OPTIONS+=(--no-lock); fi
}

open_storage() {
  if [ -n "${HR_REPOSITORY:-}" ]; then  # another place than the Storage Box
    export RESTIC_REPOSITORY=$HR_REPOSITORY
    storage_options
    return
  fi
  local ssh=(-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$STATE/known_hosts")
  [ -f "$STATE/key" ] || ssh-keygen -q -t ed25519 -N "" -C "harrbor-restore" -f "$STATE/key"
  while :; do
    if [ -s "$STATE/box" ]; then
      HR_BOX=$(cat "$STATE/box")
    else
      title "Where the backup is"
      say "Hetzner Console > Storage Boxes > your box. The name looks like u123456."
      HR_BOX=""
      ask HR_BOX "Storage Box name:"
      [[ "$HR_BOX" =~ ^u[0-9]+(-sub[0-9]+)?$ ]] || { say "That does not look right. It starts with u, then numbers."; continue; }
    fi
    local host="$HR_BOX.your-storagebox.de"
    if ! echo pwd | sftp -q -b - -P 23 -i "$STATE/key" -o BatchMode=yes "${ssh[@]}" "$HR_BOX@$host" >/dev/null 2>&1; then
      say "Now the password of the Storage Box. Forgotten? Set a new one in the Hetzner Console."
      if ! ssh -p 23 "${ssh[@]}" -o PreferredAuthentications=password,keyboard-interactive \
        "$HR_BOX@$host" install-ssh-key <"$STATE/key.pub" >>"$LOG" 2>&1 ||
        ! echo pwd | sftp -q -b - -P 23 -i "$STATE/key" -o BatchMode=yes "${ssh[@]}" "$HR_BOX@$host" >/dev/null 2>&1; then
        say "That did not open the Storage Box. Check the name and password, and that SSH support is on for the box."
        rm -f "$STATE/box"
        continue
      fi
    fi
    echo "$HR_BOX" >"$STATE/box"
    break
  done
  export RESTIC_REPOSITORY="sftp://$HR_BOX@$host:23/harrbor-backups"
  storage_options
}

open_backup() {
  title "Your backup's password"
  say "The one the backup is locked with. Without it nobody can open the backup."
  local given=${HR_BACKUP_PASSWORD:-} answer
  while :; do
    if [ -n "$given" ]; then RESTIC_PASSWORD=$given; else ask_secret RESTIC_PASSWORD "Backup password:"; fi
    export RESTIC_PASSWORD
    say "Opening the backup..."
    if SNAPSHOTS=$(restic "${RESTIC_OPTIONS[@]}" snapshots --tag full --json 2>"$STATE/error"); then break; fi
    cat "$STATE/error" >>"$LOG"
    if grep -qi "wrong password" "$STATE/error"; then
      say "That is not the right password."
    else
      say "The backup did not open: $(tail -1 "$STATE/error")"
    fi
    [ -z "$given" ] || exit 1
  done
  if [ ! -s "$STATE/snapshot" ]; then
    python3 - "$SNAPSHOTS" >"$STATE/list" <<'PY'
import json, sys
for s in sorted(json.loads(sys.argv[1]), key=lambda s: s["time"], reverse=True):
    print(s["short_id"], s["time"][:10], s["time"][11:16], "UTC")
PY
    [ -s "$STATE/list" ] || stop "There is no backup in there."
    title "Which backup?"
    awk '{printf "  %d  %s %s %s\n", NR, $2, $3, $4}' "$STATE/list" | head -12
    while :; do
      answer=${HR_SNAPSHOT:-}
      [ -n "$answer" ] || read -r -p "Press Enter for the newest, or type a number: " answer </dev/tty
      answer=$(sed -n "${answer:-1}p" "$STATE/list" 2>/dev/null | cut -d' ' -f1)
      [ -z "$answer" ] || break
    done
    echo "$answer" >"$STATE/snapshot"
  fi
}

# -------------------------------------------------------------------- steps ---

step() { # name, words, function
  done_before "$1" && { say "  ok  $2"; return; }
  printf '  ..  %s' "$2"
  echo "=== $(date -u +%FT%TZ) $2" >>"$LOG"
  local rc
  set +e
  (set -euo pipefail; "$3") >>"$LOG" 2>&1 </dev/null
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    printf '\r  --  %s\n\n' "$2"
    tail -12 "$LOG"
    stop "This step did not finish. Run it again to go on from here. Everything it did is in $LOG"
  fi
  touch "$STATE/done/$1"
  printf '\r  ok  %s\n' "$2"
}

wait_for() { # seconds, command
  local end=$((SECONDS + $1))
  shift
  until "$@" >/dev/null 2>&1; do
    [ "$SECONDS" -lt "$end" ] || { echo "Gave up waiting for: $*"; return 1; }
    sleep 3
  done
}

install_tools() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get install -qy restic openssh-client curl git python3
}

install_programs() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get install -qy fuse3 rclone unzip cron python3-venv python3-pip sudo
  if ! docker compose version >/dev/null 2>&1; then
    apt-get install -qy docker.io docker-compose-v2 docker-buildx
  fi
  systemctl enable --now docker cron
  timedatectl set-timezone Etc/UTC  # the backup's schedule counts on it
  if [ -z "$(swapon --show)" ]; then
    fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
  fi
  # Everything runs as "ubuntu", with the number it had on the old server when free.
  if ! id ubuntu >/dev/null 2>&1; then
    if getent passwd 1001 >/dev/null || getent group 1001 >/dev/null; then
      useradd -m -s /bin/bash -U ubuntu
    else
      groupadd -g 1001 ubuntu
      useradd -m -s /bin/bash -u 1001 -g 1001 ubuntu
    fi
  fi
  usermod -aG docker ubuntu
  # The nightly backup and the watchdog need this.
  echo 'ubuntu ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/91-harrbor
  chmod 440 /etc/sudoers.d/91-harrbor
  rm -rf "$STATE/source"
  git clone -q --depth 1 ${HR_BRANCH:+-b "$HR_BRANCH"} "$REPO_URL" "$STATE/source"
}

fetch_backup() {
  local leave=(--exclude "$TIPI/backups")
  if is_trial; then
    # What could reach the real Drive, addresses or backup is never unpacked.
    leave+=(--exclude /home/ubuntu/.config --exclude /etc --exclude /usr/local/bin
      --exclude "$HOME_DIR/cloudflared" --exclude "$HOME_DIR/direct" --exclude "$HOME_DIR/backups")
  else
    # These files are on Google Drive itself.
    leave+=(--exclude /mnt)
  fi
  rm -rf "$STAGE"
  install -d -m 700 "$STAGE"
  restic "${RESTIC_OPTIONS[@]}" restore "$(cat "$STATE/snapshot")" --target "$STAGE" "${leave[@]}"
  [ -s "$DB/nextcloud.sql" ] && [ -s "$DB/harrbor.db" ] && [ -d "$STAGE$API" ]
}

adopt() { # folder: files of the old server's "ubuntu" become this one's
  local uid gid
  uid=$(cat "$STATE/old-uid")
  gid=$(cat "$STATE/old-gid")
  [ "$uid" = "$(id -u ubuntu)" ] || find "$1" -xdev -uid "$uid" -exec chown -h "$(id -u ubuntu)" {} +
  [ "$gid" = "$(id -g ubuntu)" ] || find "$1" -xdev -gid "$gid" -exec chgrp -h "$(id -g ubuntu)" {} +
}

database() { # copy in the backup, place on the server
  [ -s "$DB/$1" ] || return 0
  install -d "$(dirname "$2")"
  rm -f "$2-wal" "$2-shm"
  cat "$DB/$1" >"$2"
}

place_files() {
  [ -e "$HOME_DIR" ] || mv "$STAGE$HOME_DIR" "$HOME_DIR"
  [ -s "$STATE/old-uid" ] || stat -c %u "$API" >"$STATE/old-uid"
  [ -s "$STATE/old-gid" ] || stat -c %g "$API" >"$STATE/old-gid"
  adopt "$HOME_DIR"
  # Databases are copied apart during a backup, so they are whole.
  database harrbor.db "$API/data/harrbor.db"
  database photos-photos.db "$API/data/library/photos.db"
  database photos-jobs.db "$API/worker/jobs.db"
  database harrbor-mcp.db "$HOME_DIR/harrbor-mcp/data/mcp.db"
  [ ! -e "$HOME_DIR/harrbor-mcp/data/mcp.db" ] || chown ubuntu:ubuntu "$HOME_DIR/harrbor-mcp/data/mcp.db"
  local copy id
  for copy in "$DB"/wealthfolio-*.db; do
    [ -e "$copy" ] || continue
    id=$(basename "$copy" .db)
    database "$(basename "$copy")" "$TIPI/app-data/harrbor/wealthfolio/data/profiles/${id#wealthfolio-}/app.db"
  done
  install -d "$API/worker"
  install -d -m 700 "$API/data/worker"
  install -d -o ubuntu -g ubuntu "$HOME_DIR/harrbor-mcp/ctl"
  # Runtipi's own program tells which processor the backup is from.
  case "$(python3 -c 'import sys; print(open(sys.argv[1], "rb").read(20)[18])' "$TIPI/runtipi-cli" 2>/dev/null)" in
    183) echo aarch64 ;;
    62) echo x86_64 ;;
    *) uname -m ;;
  esac >"$STATE/backup-processor"
}

drive_from_backup() { # a trial: plain folders, filled from the backup
  install -d -o ubuntu -g ubuntu /mnt/work /mnt/gdrive /mnt/harrbor-photos /mnt/harrbor-photos/library /mnt/gdrive/Work-Nextcloud
  [ -e /mnt/work/data ] || mv "$STAGE/mnt/work/data" /mnt/work/data
  [ -e /mnt/gdrive/Personal-Harrbor ] || mv "$STAGE/mnt/backup-ro/personal" /mnt/gdrive/Personal-Harrbor
  adopt /mnt/gdrive
  install -d -o ubuntu -g ubuntu /mnt/gdrive/Personal-Harrbor/Photos
  grep -q ' /mnt/harrbor-photos/library ' /etc/fstab ||
    echo '/mnt/gdrive/Personal-Harrbor/Photos /mnt/harrbor-photos/library none bind 0 0' >>/etc/fstab
  mountpoint -q /mnt/harrbor-photos/library || mount /mnt/harrbor-photos/library
}

drive_from_google() {
  local u=(-o ubuntu -g ubuntu) unit arch version new
  install -d "${u[@]}" /home/ubuntu/.config /home/ubuntu/.config/rclone /mnt/gdrive /mnt/work /mnt/harrbor-photos \
    /var/cache/rclone-photos /var/cache/rclone-work /var/cache/rclone-work/data
  for unit in /mnt/work/data /mnt/harrbor-photos/library /mnt/backup-ro/personal; do
    mountpoint -q "$unit" || install -d "${u[@]}" "$unit"
  done
  install "${u[@]}" -m 600 "$STAGE/home/ubuntu/.config/rclone/rclone.conf" /home/ubuntu/.config/rclone/rclone.conf
  grep -q '^user_allow_other' /etc/fuse.conf || echo user_allow_other >>/etc/fuse.conf
  if ! "$HOME_DIR/bin/rclone" version >/dev/null 2>&1; then
    case "$(uname -m)" in x86_64) arch=amd64 ;; *) arch=arm64 ;; esac
    version=v1.76.1
    new=$(mktemp -d)
    (
      cd "$new"
      curl -fsSLO "https://downloads.rclone.org/$version/rclone-$version-linux-$arch.zip"
      curl -fsSL "https://downloads.rclone.org/$version/SHA256SUMS" | grep " rclone-$version-linux-$arch.zip\$" | sha256sum -c -
      unzip -q "rclone-$version-linux-$arch.zip"
      install -o ubuntu -g ubuntu -m 755 rclone-*/rclone "$HOME_DIR/bin/rclone"
    )
    rm -rf "$new"
  fi
  install -m 644 "$STAGE"/etc/systemd/system/rclone-*.service /etc/systemd/system/
  systemctl daemon-reload
  for unit in "$STAGE"/etc/systemd/system/rclone-*.service; do systemctl enable --now "$(basename "$unit")"; done
  # An empty or wrong Drive must not pass for the real one.
  wait_for 90 test -f /mnt/harrbor-photos/library/.harrbor-photos
  wait_for 90 test -d /mnt/work/data/Users
}

connect_drive() { if is_trial; then drive_from_backup; else drive_from_google; fi; }

occ() { docker exec -u www-data harrbor-nextcloud-work php occ "$@"; }
team_database() { docker exec -i harrbor-nextcloud-db sh -c "mariadb -h127.0.0.1 -u\"\$MYSQL_USER\" -p\"\$MYSQL_PASSWORD\" \"\$MYSQL_DATABASE\" $1"; }

pdf_reader() { # Strata's PDF reader is made for one kind of processor
  local folder=$NC/html/data/strata-python info version new part
  info=$(find "$folder" -maxdepth 1 -iname 'pymupdf-*.dist-info' 2>/dev/null | head -1)
  [ -n "$info" ] || return 0
  version=$(basename "$info" .dist-info)
  new=$(mktemp -d)
  pip3 install -q --no-deps --only-binary=:all: --python-version 311 --implementation cp --abi abi3 \
    --platform "manylinux_2_28_$(uname -m)" --target "$new" "pymupdf==${version#*-}"
  for part in "$new"/*; do
    rm -rf "${folder:?}/$(basename "$part")"
    cp -R "$part" "$folder/"
  done
  chown -R 33:33 "$folder"
  rm -rf "$new"
}

restore_nextcloud() {
  local version image users
  version=$(sed -nE "s/^ *'version' => '([0-9]+\.[0-9]+\.[0-9]+).*/\1/p" "$NC/html/config/config.php")
  image=nextcloud:$version-apache
  docker pull -q "$image" || { image=nextcloud:${version%%.*}-apache; docker pull -q "$image"; }
  install -d "$NC/db" "$NC/html/nc-cache" "$NC/html/themes"
  # Nextcloud's own program is not in the backup. Putting the same version in
  # place first keeps it from setting itself up as a new, empty Nextcloud.
  docker run --rm --entrypoint sh -v "$NC/html:/new" "$image" -c \
    'cd /usr/src/nextcloud && tar cf - --exclude=./config --exclude=./data --exclude=./custom_apps . | tar xf - -C /new'
  chown 33:33 "$NC/html"
  find "$NC/html" -mindepth 1 -maxdepth 1 ! -name data -exec chown -Rh 33:33 {} +
  same_processor || pdf_reader
  cd "$NC"
  docker compose up -d nextcloud-db nextcloud-redis
  wait_for 180 team_database "-e 'select 1'"
  team_database "" <"$DB/nextcloud.sql"
  docker compose up -d
  wait_for 300 curl -fsS http://127.0.0.1:8081/status.php
  if grep -q '"needsDbUpgrade":true' <<<"$(occ status --output=json)"; then occ upgrade -n; fi
  occ maintenance:mode --off
  if is_trial; then
    occ config:system:set overwritehost --value=localhost:8081
    occ config:system:set overwriteprotocol --value=http
    occ config:system:set overwrite.cli.url --value=http://localhost:8081
    # The Word editor of this copy, not the team's.
    if occ config:app:get strata word_url >/dev/null; then occ config:app:set strata word_url --value=http://localhost:8082; fi
  else
    # Devices must not take files that are newer than the backup for deleted ones.
    occ maintenance:data-fingerprint
    occ files:scan --all -q || echo "Some files could not be read."
    occ groupfolders:scan --all -q || echo "Some team folders could not be read."
  fi
  occ maintenance:update:htaccess
  users=$(occ user:list --output=json | python3 -c 'import json, sys; print(len(json.load(sys.stdin)))')
  [ "$users" -gt 0 ]
}

tipi_release() { # file in Runtipi's release, for this processor
  local file=$1 new
  new=$(mktemp -d)
  curl -fsSL -o "$new/$file" "https://github.com/runtipi/runtipi/releases/download/$(cat "$TIPI/VERSION")/$file"
  tar -xzf "$new/$file" -C "$new"
  install -o ubuntu -g ubuntu -m 755 "$(find "$new" -type f -name 'runtipi-cli*' ! -name '*.gz' | head -1)" "$TIPI/runtipi-cli"
  rm -rf "$new"
}

restore_engine() {
  local arch gateway
  arch=$(uname -m)
  cd "$TIPI"
  if ! same_processor; then
    tipi_release "runtipi-cli-linux-$arch.tar.gz"
    curl -fsSL -o .docker/cli-plugins/docker-compose "https://github.com/docker/compose/releases/download/v5.8.1/docker-compose-linux-$arch"
    curl -fsSL "https://github.com/docker/compose/releases/download/v5.8.1/docker-compose-linux-$arch.sha256" |
      sed 's/ \*\?docker-compose.*$/  .docker\/cli-plugins\/docker-compose/' | sha256sum -c -
    chmod +x .docker/cli-plugins/docker-compose
  fi
  install -d repos logs backups data
  ./.docker/cli-plugins/docker-compose --env-file .env -f docker-compose.yml up -d runtipi-db
  wait_for 120 docker exec runtipi-db pg_isready -h 127.0.0.1 -U tipi
  docker exec runtipi-db psql -q -U tipi -d postgres -c 'DROP DATABASE IF EXISTS tipi WITH (FORCE)' -c 'CREATE DATABASE tipi'
  docker exec -i runtipi-db psql -q -v ON_ERROR_STOP=1 -U tipi tipi <"$DB/runtipi.sql"
  ./tipi start --env-file ./harrbor.env
  # It only takes changes through its own network's door, which differs per server.
  gateway=$(docker network inspect runtipi_tipi_main_network --format '{{(index .IPAM.Config 0).Gateway}}')
  if ! grep -q "\"$gateway/32\"" state/settings.json 2>/dev/null; then
    python3 - state/settings.json "$gateway/32" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
settings = json.loads(path.read_text()) if path.exists() else {}
settings["trustedProxyIps"] = sys.argv[2]
path.write_text(json.dumps(settings, indent=2))
PY
    ./tipi restart --env-file ./harrbor.env
  fi
  wait_for 240 curl -fsS http://127.0.0.1:8180/api/health
}

restore_harrbor() {
  local image
  cd "$API"
  image=$(sed -nE 's/^ *image: (ghcr\.io\/howlesh3347\/photos-worker:\S+)/\1/p' docker-compose.yml)
  # Published for the old server's kind of processor only.
  if [ -n "$image" ] && { ! same_processor || ! docker pull -q "$image"; }; then
    docker build -q -t "$image" "$STATE/source/server/photos-worker"
  fi
  docker compose up -d --build
  wait_for 120 curl -fsS http://127.0.0.1:8080/health
  cd "$HOME_DIR/harrbor-mcp"
  rm -rf .venv
  sudo -u ubuntu python3 -m venv .venv
  sudo -u ubuntu .venv/bin/pip install -q -r requirements.txt
  install -m 644 "$STATE"/source/server/harrbor-mcp/harrbor-mcp*.service /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable --now harrbor-mcp-ctl harrbor-mcp
}

wealthfolio_image() { sed -nE 's/^ *image: "?(harrbor\/wealthfolio:[^" ]+)"?.*/\1/p' "$TIPI/apps/harrbor/wealthfolio/docker-compose.generated.yml" 2>/dev/null | head -1 || true; }

# Harrbor's own copy of Wealthfolio is not published. It is in the backup for the
# same kind of processor, and is otherwise made here, which takes a while.
restore_wealthfolio() {
  local image tag saved
  image=$(wealthfolio_image)
  [ -n "$image" ] && [ -z "${HR_SKIP_WEALTHFOLIO:-}" ] || return 0
  tag=${image#*:}
  saved=$DB/images/wealthfolio-$tag.tar
  if same_processor && [ -s "$saved" ]; then docker load -q -i "$saved"; fi
  cat >"$STATE/wealthfolio.sh" <<SH
#!/bin/bash
set -euo pipefail
docker image inspect $image >/dev/null 2>&1 ||
  HARRBOR_BUILD_CPUS=$(nproc) bash $STATE/source/server/wealthfolio/build.sh ${tag%-h*} ${tag##*-h}
cd $TIPI/apps/harrbor/wealthfolio
docker compose -p wealthfolio_harrbor --env-file $TIPI/app-data/harrbor/wealthfolio/app.env -f docker-compose.generated.yml up -d
# Tells Runtipi too, which could not start it before it was made.
docker exec harrbor-api python -c "from app import _server_apps; from server_apps import RuntipiClient; RuntipiClient(_server_apps).call('start_app', {'urn': 'wealthfolio:harrbor'})" || true
touch $STATE/done/wealthfolio-ready
SH
  systemctl reset-failed harrbor-wealthfolio 2>/dev/null || true
  systemctl is-active -q harrbor-wealthfolio ||
    systemd-run --unit=harrbor-wealthfolio --collect --setenv=HOME=/root bash -c "bash $STATE/wealthfolio.sh >>$LOG 2>&1"
}

turn_on_backup() {
  local u=(-o ubuntu -g ubuntu)
  install -d "${u[@]}" -m 700 /home/ubuntu/.ssh
  if [ -f "$STATE/key" ]; then
    install "${u[@]}" -m 600 "$STATE/key" /home/ubuntu/.ssh/hetzner_backup_ed25519
    install "${u[@]}" -m 644 "$STATE/known_hosts" /tmp/known_hosts.harrbor
    cat /tmp/known_hosts.harrbor >>/home/ubuntu/.ssh/known_hosts
    rm -f /tmp/known_hosts.harrbor
    chown ubuntu:ubuntu /home/ubuntu/.ssh/known_hosts
  fi
  touch /var/log/harrbor-backup.log
  chown ubuntu:ubuntu /var/log/harrbor-backup.log
  install -m 755 "$STAGE"/usr/local/bin/nextcloud-work-*.sh /usr/local/bin/
  install -m 644 "$STAGE"/etc/cron.d/nextcloud-work-* /etc/cron.d/
  grep -v '# strata-test' "$DB/crontab-ubuntu.txt" | crontab -u ubuntu -
}

open_addresses() {
  cd "$HOME_DIR/cloudflared"
  docker compose up -d
  cd "$HOME_DIR/direct"
  local try
  for try in 1 2 3 4; do
    docker compose up -d && return 0
    echo "Try $try: this uses port 443 now:"
    ss -ltnp 'sport = :443'
    sleep 15
  done
  return 1
}

view_trial() { # lets the owner's PC reach Wealthfolio, through its own connection only
  local address
  address=$(docker ps -q --filter name=wealthfolio | head -1 | xargs -r docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' | awk '{print $1}')
  [ -n "$address" ] || return 0
  systemctl stop harrbor-view.socket harrbor-view.service 2>/dev/null || true
  systemd-run --unit=harrbor-view --socket-property=ListenStream=127.0.0.1:8088 \
    /usr/lib/systemd/systemd-socket-proxyd "$address:8088"
}

# ------------------------------------------------------------------- checks ---

check() { # words, command
  local words=$1
  shift
  if "$@" >/dev/null 2>&1; then say "  ok  $words"; else say "  --  $words: not working yet"; BAD=1; fi
}
strata_on() { grep -q '"strata"' <<<"$(occ app:list --enabled --output=json)"; }
team_files() { [ "$(find /mnt/work/data/Users -type f -print -quit | wc -l)" = 1 ]; }
pictures() { # every picture the library knows is there
  python3 - "$API/data/library/photos.db" /mnt/harrbor-photos/library <<'PY'
import pathlib, sqlite3, sys
db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
root = pathlib.Path(sys.argv[2])
paths = [row[0] for row in db.execute("SELECT path FROM pictures")]
sys.exit(any(not (root / path).is_file() for path in paths))
PY
}

final_checks() {
  BAD=0
  title "Checking"
  check "Nextcloud opens" curl -fsS http://127.0.0.1:8081/status.php
  check "The team's files are there" team_files
  if [ -d "$NC/html/custom_apps/strata" ]; then check "Strata is on" strata_on; fi
  check "The Word editor of Strata" wait_for 180 curl -fsS http://127.0.0.1:8082/healthcheck
  check "Harrbor answers" curl -fsS http://127.0.0.1:8080/health
  if [ -s "$API/data/library/photos.db" ]; then check "Every picture of Photos is there" pictures; fi
  check "The engine of the server apps" curl -fsS http://127.0.0.1:8180/api/health
  if [ -n "$(wealthfolio_image)" ] && [ -z "${HR_SKIP_WEALTHFOLIO:-}" ]; then
    if docker image inspect "$(wealthfolio_image)" >/dev/null 2>&1; then wait_for 60 done_before wealthfolio-ready >/dev/null || true; fi
    if done_before wealthfolio-ready; then
      say "  ok  Wealthfolio"
    elif systemctl is-active -q harrbor-wealthfolio; then
      say "  ..  Wealthfolio is still being made. It starts by itself, in about an hour."
    else
      say "  --  Wealthfolio: not working yet"
      BAD=1
    fi
  fi
}

address_help() {
  local ip name
  ip=$(curl -4fsS --max-time 10 https://ifconfig.me || hostname -I | awk '{print $1}')
  for name in "${DIRECT_NAMES[@]}"; do
    [ "$(getent ahostsv4 "$name" | awk 'NR==1 {print $1}')" = "$ip" ] && continue
    title "One thing for you: the address of $name"
    say "Cloudflare > the domain > DNS > Records. Change $name to this address:"
    say "  $ip"
  done
  say ""
  say "Also open port 443 for this server if your provider has a firewall."
}

main() {
  title "Restore the Harrbor setup"
  check_server
  choose_mode
  title "Getting ready"
  step tools "Tools to read the backup" install_tools
  check_old_server_off
  if ! done_before files; then
    open_storage
    open_backup
  fi
  title "Restoring. You can leave it alone from here."
  step programs "Programs the server needs" install_programs
  step fetched "Your backup, downloaded and unlocked" fetch_backup
  step files "Files and databases in place" place_files
  step drive "$(is_trial && echo "Files from the backup" || echo "Google Drive connected")" connect_drive
  step nextcloud "Nextcloud and Strata" restore_nextcloud
  step engine "The engine of the server apps" restore_engine
  step harrbor "Harrbor, Files and Photos" restore_harrbor
  step wealthfolio "Wealthfolio" restore_wealthfolio
  if is_trial; then
    # The copy keeps nothing that opens the real backup.
    rm -f "$STATE/key" "$STATE/key.pub"
  else
    step addresses "Web addresses" open_addresses
    step backup "Nightly backup" turn_on_backup
  fi
  final_checks
  if [ "$BAD" = 1 ]; then stop "Not everything works yet. Everything it did is in $LOG"; fi
  rm -rf "$STAGE"
  if is_trial; then
    title "The trial copy is ready."
    say "Restore Harrbor on your PC can open it. Changes in it stay in it."
    exit "$TRIAL_DONE"
  fi
  address_help
  title "Done. This server has taken over."
}

if [ "${1:-}" = view ]; then
  { [ -s "$STATE/mode" ] && is_trial; } || stop "There is no trial copy on this server."
  view_trial >>"$LOG" 2>&1 || true
else
  main
fi
