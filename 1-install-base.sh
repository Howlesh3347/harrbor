#!/bin/bash
# Installer 1 of 2: UmbrelOS (pinned, tested version) + Nextcloud + ONLYOFFICE on a fresh Ubuntu 24.04 server.
#   Run on the server as root:   bash /root/server-kit/1-install-base.sh
# It asks for this server's details (IP, domains, ports, optional Cloudflare API token) and remembers them.
# Safe to run again: finished steps are skipped. The steps it runs: bash setup.sh steps   (installer 1)
exec bash "$(dirname "$(readlink -f "$0")")/setup.sh" installer 1
