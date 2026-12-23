# Immich

Immich from Runtipi's own store, with Harrbor's changes on top in
`server/runtipi/user-config/migrated/immich/docker-compose.yml`. The store keeps
Immich up to date; the changes stay.

| What | Where |
|---|---|
| Original photos, and Immich's daily database copies | Google Drive, `Personal-Harrbor/Immich` (`/mnt/immich`) |
| Thumbnails, converted videos, profile pictures | `/opt/harrbor/immich` on the server; Immich can make them again |
| Live database | `runtipi/app-data/migrated/immich/data/db` |

- If Google Drive is away, Immich does not start, so nothing is saved to the
  wrong place. It starts again by itself when Drive is back.
- The nightly backup takes the originals and Immich's database copies. The live
  database and `/opt/harrbor/immich` are left out.
- Face grouping and smart search are off, to keep the server free.
- Cloudflare refuses uploads over 100 MB, so a longer video fails from outside.
- Do not rename or delete files in the `Immich` folder. Immich would lose them.

## New server

1. `server/immich/setup.sh`
2. Install Immich from the App store, with the sign-in on.
3. `server/immich/defaults.sh`
4. Create the owner account straight away: whoever comes first owns it.
5. To restore, choose "Restore from backup" on Immich's first page.
