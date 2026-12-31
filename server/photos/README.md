# Photos on the server

Two parts, both started by `server/harrbor-api/docker-compose.yml`.

- **The library** is in `harrbor-api` (`own_library.py`). The originals are
  ordinary files in `Personal-Harrbor/Photos/<year>/<month>/` on Google Drive,
  mounted by `rclone-photos.service`. Albums, stacks, favourites and dates are in
  `data/library/photos.db`, previews in `data/library/previews`.
- **The worker** (`harrbor-photos-worker`) enlarges pictures and makes them
  smaller. It has no page and no address of its own. It knows pictures only
  through `/api/v1/worker/`, with the token in `data/worker/token`. Its source is
  in the repository `photo-worker`, its queue and settings in `worker/`.

## Setting up

    server/photos/setup.sh
    cd /opt/harrbor/harrbor-api && docker compose up -d
