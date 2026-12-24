# Direct entrance

Immich's own way in, past Cloudflare, which refuses uploads over 100 MB. The
certificate is made and renewed by itself.

- Only port 443, only `immich.harrbor.com`. Everything else stays behind the
  Cloudflare tunnel, with no open ports.
- Cloudflare DNS: `immich`, type A, the server's address, **DNS only** (grey).
- Oracle: the subnet's security list allows TCP 443 from `0.0.0.0/0`.
- Set up: copy this folder to `/opt/harrbor/direct`, `sudo install -d -o root -g root data`
  (the certificates; another owner stops them), set the DNS record first, then
  `docker compose up -d`.
- Close it again: delete the DNS record (the tunnel takes over), remove the
  Oracle rule, `docker compose down`.

Never add an app here that has no strong sign-in of its own: the Runtipi sign-in
does not apply on this path.
