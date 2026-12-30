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

## Compare

`web/` adds a button to Immich's viewer for pictures in a stack: a slider, side by
side, or one at a time, with the same zoom on both. With more than two in the
stack you choose left and right below. `add.sh` puts it in Immich's page each time
Immich starts, so updates keep it. If a new version of Immich moves its buttons,
only this one is missing; `compare.js` then needs its new place.

It is for Immich in a browser. Immich's phone app cannot be extended.

## New server

1. `server/immich/setup.sh`
2. Install Immich from the App store, with the sign-in on. Its own phone app
   cannot pass that sign-in, so switch it off only after step 4.
3. `server/immich/defaults.sh`
4. Create the owner account straight away: whoever comes first owns it.
5. To restore, choose "Restore from backup" on Immich's first page.
