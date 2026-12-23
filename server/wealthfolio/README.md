# Harrbor's features for Wealthfolio

Changes to [Wealthfolio](https://wealthfolio.app/)'s own code, for a private
copy on one server. Not affiliated with or endorsed by the official project.
Wealthfolio is a trademark of Teymz Inc. Its code and these changes are under
the AGPL-3.0. Its trademark rules do not allow publishing a changed copy under
its name, so **never push the image or offer it to others**; only this source is
public.

| Feature | What it does | Where |
|---|---|---|
| `live_prices` | Refreshes prices every 5 minutes to 6 hours | background work |
| `psx_prices` | Pakistan Stock Exchange: company search, delayed prices and history from [PSX Lens](https://psxlens.com) (CC BY 4.0, keep the credit on the settings page) | a price source, the search, and the exchange list |
| `gold_tola` | Gold by the tola: world price, exchange rate, local adjustment | a price source, and the weight units |
| `dip_alerts` | Alerts below the recent high; works better with the ones above; bonus shares on PSX are not a dip | background work |
| `deposit_split` | Keeps a share of a monthly deposit for dips | the rebalancing worksheet |

All switches and settings are in Wealthfolio under **Settings > Harrbor
features**. Switching one off warns about what relies on it, and never deletes
anything. The links are in `files/crates/core/src/harrbor/features.rs`.

## Files

- `files/`: new files, copied in as they are.
- `patches/base.patch`: the menu entry, the page, the address and the background
  work. Must fit.
- `patches/<feature>.patch`: changes to existing files for one feature. If it no
  longer fits a new version, that feature is left out and the rest still builds.

## New Wealthfolio version

1. `./prepare.sh <version> /tmp/wf` shows what fits. CI runs the tests on it.
2. On the server: `./build.sh <version> <revision>`. It takes about an hour.
3. Set the image, `version` and a higher `tipi_version` in
   `server/app-store/apps/wealthfolio`, publish the store, and update the app in
   Harrbor.
