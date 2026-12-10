# Cloudflare speed settings for the dashboard (harrbor.com)

> Reference with the original server's values. `setup.sh` writes a copy filled in with **your** server's values to `cloudflare-ready/` (or run `bash setup.sh cloudflare`).

These make the dashboard and Umbrel Studio load fast and pick up Studio updates quickly.
None of them is needed for things to WORK; they are speed-ups.

## 1. Cache Rules  (harrbor.com > Caching > Cache Rules > Create rule)

Create these four, in this order. "Custom filter expression" > Edit expression, paste the expression.
Every expression starts with `http.host eq "harrbor.com"`, so the app addresses (immich.harrbor.com
and so on) are never cached by these rules: an app's /fonts/ or /locales/ may sit behind the login.

| # | Name | Expression | Settings |
|---|---|---|---|
| 1 | studio-api-no-cache | `(http.host eq "harrbor.com" and starts_with(http.request.uri.path, "/studio/api/"))` | Cache eligibility: **Bypass cache** |
| 2 | studio-media | `(http.host eq "harrbor.com" and starts_with(http.request.uri.path, "/studio/media/"))` | **Eligible for cache**; Edge TTL: **Use cache-control header if present** |
| 3 | studio-code | `(http.host eq "harrbor.com" and http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"})` | **Eligible for cache**; Edge TTL: **Ignore cache-control header, 30 days** |
| 4 | umbrel-locales-fonts | `(http.host eq "harrbor.com" and (starts_with(http.request.uri.path, "/locales/") or starts_with(http.request.uri.path, "/fonts/")))` | **Eligible for cache**; Edge TTL: **Ignore cache-control header, 1 day** |

Because of rule 3, Cloudflare keeps studio.js/css for 30 days. Nothing needs purging after a Studio update:
the dashboard loads them as `studio.js?v=<fingerprint>`, so a new Studio has a new address and the old copy is
simply never asked for again (Studio's installer and its 5-minute repair keep the address current).

## 2. Response header  (harrbor.com > Rules > Transform Rules > Modify Response Header > Create)

- Name: browser-revalidate
- Expression:
  `(http.host eq "harrbor.com" and (http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"} or starts_with(http.request.uri.path, "/locales/") or starts_with(http.request.uri.path, "/fonts/")))`
- Set static: header `Cache-Control`, value `max-age=60, stale-while-revalidate=604800`

Effect: browsers use their copy instantly, and fetch a fresh one in the background at most once a minute.

## 3. Switches (do these on BOTH domains)

| Where | Setting |
|---|---|
| Caching > Tiered Cache | **Smart Tiered Caching** on |
| Caching > Configuration > Browser Cache TTL | **Respect Existing Headers** |
| Speed > Optimization > Protocol Optimization | **0-RTT Connection Resumption** on |

Not used on purpose: **Argo Smart Routing** (paid). Web Analytics / RUM beacon on harrbor.com is
harmless (the dashboard's security policy blocks it).
