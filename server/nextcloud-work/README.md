# Team Nextcloud (Isolated Work Stack)

Runs completely isolated from personal Harrbor data:

- **No ONLYOFFICE Document Server** (teammates edit locally via ONLYOFFICE Desktop).
- **One-way storage isolation:** Mounts only `/mnt/gdrive/Work-Nextcloud` — never `/Personal-Harrbor`.
- Bound strictly to `127.0.0.1:8081` (expose via Cloudflare Tunnel on a work subdomain such as `work.harrbor.com`).
- Includes `mariadb:11`, `redis:7-alpine`, and `nextcloud:30-apache` (ARM64-native).
