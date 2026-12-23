# Harrbor's app store for Runtipi

Apps that Runtipi's own store does not have, and apps we have changed. Runtipi
reads this folder from the branch `claude/app-store`:

    https://github.com/Howlesh3347/harrbor/tree/claude/app-store

Publish a change with `server/app-store/publish.sh`. Raise `tipi_version` in the
app's `config.json` each time, or Runtipi will not offer the update.

Every app here relies on the Runtipi sign-in. Harrbor always installs them with
it switched on.
