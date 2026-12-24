# Direct entrance

The way in past Cloudflare. It is quicker, and uploads may be over 100 MB. The
certificates are made and renewed by themselves.

| Name | Goes to | Sign-in |
|---|---|---|
| `immich` | Immich | its own |
| `api` | Harrbor's own API | Harrbor's |
| `foto-scale`, `wealthfolio` | Runtipi's router | Runtipi's |

- Only port 443, only these names. Everything else stays behind the Cloudflare
  tunnel, with no open ports.
- Cloudflare DNS, for each name: type A, the server's address, **DNS only** (grey).
- Oracle: the subnet's security list allows TCP 443 from `0.0.0.0/0`.
- Set up: copy this folder to `/opt/harrbor/direct`, `sudo install -d -o root -g root data`
  (the certificates; another owner stops them), set the DNS records first, then
  `docker compose up -d`.
- Add an app: its DNS record first, then its name in `Caddyfile` beside
  `foto-scale`, then `docker compose restart`. An app may skip the router only
  when it has a strong sign-in of its own. Remove `Cf-*` headers for an app that
  reads them: here anyone could send them.
- Take a name back: delete its DNS record (the tunnel takes over) and its name here.
