# Runtipi: the server app engine

Installs and runs ready-made server apps for Harrbor. It lives in
`/opt/harrbor/runtipi` on harrbor-oci and only answers on that server.

## Set up on a new server

1. Create `/opt/harrbor/runtipi` and copy this folder into it.
2. Download `runtipi-cli-linux-aarch64.tar.gz` from Runtipi's GitHub release,
   check its SHA-256 against the release page, and unpack it as `runtipi-cli`.
3. Put the official `docker-compose-linux-aarch64` (checked the same way) at
   `.docker/cli-plugins/docker-compose`.
4. `chmod +x runtipi-cli tipi .docker/cli-plugins/docker-compose && chmod 750 .`
5. `./tipi start --env-file ./harrbor.env`
6. Copy `trusted-proxy.json` to `state/settings.json`, then `./tipi restart`.
   Without it, Runtipi refuses every change made through Cloudflare's tunnel.
   The address is the gateway of Runtipi's Docker network. Check it with
   `docker network inspect runtipi_tipi_main_network`. The value is text, not
   a list: a list stops Runtipi from starting.

7. Copy `harrbor-routes.yml` to `traefik/dynamic/`. It is picked up at once.

Its address is `runtipi.harrbor.com`. Each server app uses its own name the same
way, such as `wealthfolio.harrbor.com`.

Always use `./tipi`, never `./runtipi-cli` directly.

## How Harrbor uses it

`server/harrbor-api/server_apps.py` calls Runtipi's agent interface at
`http://runtipi:3000/api/mcp` over the private Docker network. The owner makes
the access key in Runtipi (Settings > Security > Agent access) and pastes it in
Harrbor, which keeps it in `data/runtipi_key`. Keys last up to 365 days.

Apps are installed without open ports, at `<name>.harrbor.com`.

## Addresses

The tunnel sends `*.harrbor.com` to `https://127.0.0.1:8543`, Runtipi's secure
entrance, with origin name `tipi.local` and CA `/etc/harrbor/runtipi-ca.pem`.
**Never point it at port 8180**: the sign-in is only asked for on the secure
entrance, so apps would be open to anyone. `harrbor.com` and
`runtipi.harrbor.com` go to port 8180, which serves Runtipi itself. The sign-in
page is Harrbor's, at `api.harrbor.com/sign-in`.

Our own apps are in `server/app-store`.

## After any change here

`docker exec harrbor-api python check_live.py` opens every app the way Harrbor
does. On 25 Dec 2026 a restart made Runtipi add its inner port (8543) to every
address, and no app opened in Harrbor; harrbor-api now leaves that port out.

## Sign-in

`RUNTIPI_FORWARD_AUTH_URL` in `harrbor.env` makes the router ask harrbor-api
(`sign_in.py`) instead of Runtipi before it opens an app that is installed with
its sign-in on. `harrbor-routes.yml` puts the same check in front of Runtipi's
own page. Immich is not behind it: its phone app could not get in. It signs in
through Harrbor instead (`oidc.py`, OpenID Connect).

To go back: remove that line, then `./tipi restart`. Runtipi's own sign-in is
used again at once. If harrbor-api is stopped, apps answer with an error rather
than open.

## Rules

- Ports stay on `127.0.0.1` (`user-config/tipi-compose.yml`). `tests/test_runtipi_setup.py`
  checks this.
- Create the owner account before giving it a public address: whoever registers
  first owns it.
- The nightly backup holds its database dump, settings and app data.
