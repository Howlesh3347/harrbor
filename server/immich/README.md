# Immich

Immich from Runtipi's own store, with Harrbor's changes on top in
`server/runtipi/user-config/migrated/immich/docker-compose.yml`. The store keeps
Immich up to date; the changes stay.

| What | Where |
|---|---|
| Original photos, and Immich's daily database copies | Google Drive, `Personal-Harrbor/Immich` (`/mnt/immich`) |
| New uploads, until Immich moves them to Drive | `/opt/harrbor/immich/upload` on the server |
| Thumbnails, converted videos, profile pictures | `/opt/harrbor/immich` on the server; Immich can make them again |
| Live database | `runtipi/app-data/migrated/immich/data/db` |

- If Google Drive is away, Immich does not start, so nothing is saved to the
  wrong place. It starts again by itself when Drive is back.
- The nightly backup takes the originals and Immich's database copies. It also takes uploads that are still waiting. The live
  database, thumbnails and converted videos are left out.
- Keep the storage template on in Immich. Without it, originals stay on the
  server and fill it up.
- Face grouping and smart search are off, to keep the server free.
- It has its own entrance past Cloudflare, which refuses uploads over 100 MB:
  `server/direct`.
- Do not rename or delete files in the `Immich` folder. Immich would lose them.

## What Harrbor adds

Each has a switch in Harrbor, under Settings > Apps. Harrbor's server writes what
is off into `/opt/harrbor/immich/web/features.json`; Immich reads it from there.

| Switch | What it does | Where it is |
|---|---|---|
| `compare` | Two pictures of a stack: slider, side by side, one at a time | `web/compare.js` |
| `grid_zoom` | Larger pictures: pinch, or Ctrl and the mouse wheel | `features/` |
| `smooth_swipe` | The next picture follows the finger or the mouse | `features/` |
| `no_arrows` | No arrows beside a picture; needs `smooth_swipe` | `features/` |
| `stack_count` | A small round number on stacks | `features/` |
| `album_stacks` | A stack in an album shows as one | `features/`, `web/server.mjs` |
| `phone_viewer` | Info fills a phone's screen, Back goes one step | `features/` |
| `newest_first` | Previews of the newest pictures are made first | `web/server.mjs` |

`web/add.sh` puts everything in place each time Immich starts. Whatever goes wrong
there, Immich starts as it comes.

- `features/` holds changes to Immich's own pages. They are built for one version
  of Immich. After an update, `keep-up.sh` (a timer, every half hour) builds them
  on this server and starts Immich again. Until then the pages are Immich's own.
- `web/server.mjs` changes a few lines of Immich's server. A line that looks
  different in a new version is left alone.
- When the changes no longer fit, Harrbor says so in Settings > Apps, and the
  "Immich features" check on GitHub shows where.

Immich is AGPL-3.0: only these changes are public here, not a built version.
It is for Immich in a browser and in Harrbor. Immich's own phone app cannot be
changed.

## New server

1. `server/immich/setup.sh`
2. Install Immich from the App store, with the sign-in on. Its own phone app
   cannot pass that sign-in, so switch it off only after step 4.
3. `server/immich/defaults.sh`
4. Create the owner account straight away: whoever comes first owns it.
5. To restore, choose "Restore from backup" on Immich's first page.
