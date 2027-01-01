# Google Drive (`rclone`) & Hetzner Nightly Backups (`restic`)

## 1. Connect 5 TB Google Drive
1. On your Windows PC (where a browser is available), run `rclone authorize "drive"` and copy the token JSON.
2. On `harrbor-oci`, run `rclone config` → create remote named `gdrive` (`drive` type), paste the token, and confirm folders `/Personal-Harrbor` and `/Work-Nextcloud` exist.
3. Enable `user_allow_other` in `/etc/fuse.conf`, copy `rclone-gdrive.service` to `/etc/systemd/system/`, and run:
   ```bash
   sudo systemctl daemon-reload
   sudo systemctl enable --now rclone-gdrive
   ```

## 2. Enable Nightly Encrypted Backups to Hetzner
1. Copy `.env.example` to `/opt/harrbor/backups/.env`, fill in your Hetzner Storage Box SFTP URL and encryption passphrase, and lock permissions (`chmod 600 .env`).
2. Initialize the repository once: `source .env && restic init`.
3. Add a nightly cron entry (`0 3 * * * /opt/harrbor/backups/nightly-backup.sh >> /var/log/harrbor-backup.log 2>&1`).

## 3. Restore
`server/restore` puts everything back on a new server. `restore-backup.sh` only unpacks a backup into a folder to look at.
