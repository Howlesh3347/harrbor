#!/bin/bash
# Installer 2 of 2: everything made on top of UmbrelOS (Umbrel Studio, app router, app windows, saved copy,
# your Studio settings and pictures, document plugins, copy-unlock, Cloudflare speed rules).
#   Run on the server as root, after installer 1:   bash /root/server-kit/2-install-custom.sh
# Safe to run again. The steps it runs: bash setup.sh steps   (installer 2)
exec bash "$(dirname "$(readlink -f "$0")")/setup.sh" installer 2
