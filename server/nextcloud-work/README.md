# Team Nextcloud (the work stack)

A copy of what runs in `/opt/harrbor/nextcloud-work`, apart from Harrbor's data:

- Nextcloud with MariaDB and Redis, only on `127.0.0.1:8081`. The Cloudflare
  tunnel leads to it.
- The Word editor used inside Strata, only on `127.0.0.1:8082`.
- Files are on Google Drive through `rclone-work-data.service`, in
  `Work-Nextcloud-Data` only, never `Personal-Harrbor`.
- `nextcloud-work-users-to-drive.sh` puts the files of new users there, and
  `nextcloud-work-watchdog.sh` restarts Nextcloud when it stops answering. Both
  go in `/usr/local/bin`, and `cron/` in `/etc/cron.d`.
