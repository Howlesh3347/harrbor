# The photos worker

Runs beside `harrbor-api`, without a page of its own. What it does shows in
Harrbor: **Photos > Automation**.

- Adds pictures from the browser extension, the phone's share sheet and links.
- Has them upscaled by Topaz Gigapixel on the PC, which Harrbor there works.
- Makes files smaller (WebP, or JPG with jpegli).

It reaches pictures only through `harrbor-api` (`/api/v1/worker`), with a token
that `harrbor-api` makes.

## Changing it

- Tests: `python3 -m pytest -q`. Those in a real browser need
  `PHOTOS_WORKER_TEST_BROWSER` set to a Chromium.
- A new version is `VERSION` in `photos_worker/__init__.py` and the same number in
  `server/harrbor-api/docker-compose.yml`. The workflow **Photos worker** tests it
  and publishes `ghcr.io/howlesh3347/photos-worker:<version>` once, for arm64.

## Browser extension

`extension/` is for Chrome, Edge and Firefox. Harrbor offers it in Photos >
Automation > settings. Chrome's and Edge's download comes connected. Firefox only
takes a file that Mozilla signed, so its copy is in `extension-signed/` and is
connected with the code from the same page.

After a change, give it a new version in `extension/manifest.json`. The workflow
has it signed when the repository has the secrets `AMO_JWT_ISSUER` and
`AMO_JWT_SECRET`. Its id stays `foto-scale@howlesh`, so Firefox takes a new
version as an update.
