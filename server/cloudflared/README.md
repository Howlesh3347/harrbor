# Cloudflare Tunnel Setup

Zero open ports required on Oracle Cloud.

1. In Cloudflare Zero Trust → **Networks → Tunnels → Create a tunnel**, name it `harrbor-oci`.
2. Add two **Public Hostnames**:
   - `api.harrbor.com` → `HTTP` → `127.0.0.1:8080` (`harrbor-api`)
   - `work.harrbor.com` → `HTTP` → `127.0.0.1:8081` (Isolated Team Nextcloud)
   - Leave `harrbor.com` unassigned for a possible future browser version.
3. Paste the tunnel token into `/opt/harrbor/cloudflared/.env` and start:
   ```bash
   cd /opt/harrbor/cloudflared && sudo docker compose up -d
   ```
