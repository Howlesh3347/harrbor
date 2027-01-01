# Restore everything on a new server

Puts back the team's Nextcloud with Strata, Harrbor's server part with Files and
Photos, and the server apps, from the nightly backup.

## Have these ready

| What | Where it is |
|---|---|
| IP address and password of the new server | your server provider |
| Name and password of the Storage Box | Hetzner Console > Storage Boxes. A forgotten password can be set again there. |
| **Password of the backup** | only where you saved it. Nobody can open the backup without it. |

The server needs Ubuntu 24.04, freshly installed, 8 GB of memory and 40 GB free.

## Steps

1. Double-click `Restore Harrbor.cmd` on a Windows PC and answer its questions.
   Without Windows, sign in to the server and run:

       curl -fsSL https://raw.githubusercontent.com/Howlesh3347/harrbor/main/server/restore/restore.sh -o restore.sh
       sudo bash restore.sh

2. Choose a trial or the real thing.
3. After the real thing, change the two addresses it names at Cloudflare.

If it stops, start it again: finished steps are skipped.

## Trial or real

| | Trial | Real |
|---|---|---|
| Google Drive | not connected; files come from the backup | connected |
| Web addresses, nightly backup, schedules | off | on |
| Old server | may keep running | must be off; it checks this |

A trial copy cannot become the real one. Reinstall the server first.

## What is not exact

- Changes since the last backup are lost, except files, which are on Drive.
- Strata's test copy is not in the backup.
- On another kind of processor Wealthfolio is made again, which takes a while.

`.github/workflows/restore.yml` makes a small server, backs it up with the real
script and restores it on three new machines, monthly and after every change.
Something new on the server goes in `nightly-backup.sh` **and** here;
`tests/test_restore.py` checks that.
