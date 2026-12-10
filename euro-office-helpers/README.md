# Euro-Office Helpers

Two small add-ons for Word documents in Euro-Office (ONLYOFFICE) on Nextcloud:

| Plugin | What it does |
|---|---|
| **auto-sync-cc** | Content controls that share a tag stay identical. Edit one, click out, the others update. Text only; fonts, sizes and colours are never touched. |
| **fit-images-menu** | Right-click a table: **Auto Resize Selected Cell Images** fits the pictures in the cells you selected; **Auto Resize Cell Images Toggle > Turn On / Turn Off** fits a picture automatically when you click out of its cell. |

Each plugin installs, updates and uninstalls on its own.

## The five commands you will use

Run these on the SERVER (after `ssh root@156.67.103.2`; on another server use its IP). The prompt must start with `root@`.
First install: send the zip with `scp euro-office-helpers.zip root@156.67.103.2:/root/`, log in, then
`cd /root && python3 -m zipfile -e euro-office-helpers.zip .` (full steps: GUIDE.md section 3).

```
bash /root/euro-office-helpers/install.sh                      install / reinstall everything
bash /root/euro-office-helpers/install.sh install auto-sync-cc  only one plugin (or: fit-images-menu)
bash /root/euro-office-helpers/install.sh status               what is installed right now
bash /root/euro-office-helpers/install.sh uninstall            remove everything (add a plugin name for just one)
bash /root/euro-office-helpers/install.sh autorepair on        fix itself after an update (off to stop)
bash /root/euro-office-helpers/copy-unlock.sh                  allow copying while downloads stay locked
```

Full instructions (first install, updating, reinstalling after an update, uninstalling,
troubleshooting): **GUIDE.md**.

## What is in this folder

```
README.md             this page
GUIDE.md              the complete manual
install.sh            the installer (runs on the server)
copy-unlock.sh        allows copying while downloads stay locked (GUIDE.md section 11)
plugins/auto-sync-cc/
plugins/fit-images-menu/
macros/               the same features as macros: no server access needed, you click Run
tools/                diagnostics, only needed if something must be investigated
```
