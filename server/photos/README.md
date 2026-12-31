# Photos on the server

Two parts, both started by `server/harrbor-api/docker-compose.yml`.

- **The library** is in `harrbor-api` (`own_library.py`). The originals are
  ordinary files in `Personal-Harrbor/Photos/<year>/<month>/` on Google Drive,
  mounted by `rclone-photos.service`. Albums, stacks, favourites and dates are in
  `data/library/photos.db`, previews in `data/library/previews`.
- **The worker** (`harrbor-photos-worker`) enlarges pictures and makes them
  smaller. It has no page and no address of its own. It knows pictures only
  through `/api/v1/worker/`, with the token in `data/worker/token`. Its source is
  in the repository `Foto-Scale`, its queue and settings in `worker/`.

## Setting up

    server/photos/setup.sh
    cd /opt/harrbor/harrbor-api && docker compose up -d

## From Immich

`library_copy.py` keeps Harrbor's own library the same as Immich, every ten
minutes, with the same numbers for pictures and albums. Nothing in Immich is
changed. Which one Photos uses is decided here:

    docker exec harrbor-api python library_copy.py          # copy, and tell the differences
    docker exec harrbor-api python library_copy.py own      # use Harrbor's own
    docker exec harrbor-api python library_copy.py immich   # and back

After the change to `own` the copying stops, so going back later means that
Immich does not have what was added since.
