#!/usr/bin/env bash
# Puts this folder on the branch Runtipi reads. Run after committing.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
python3 tests/test_app_store.py
git push origin "$(git subtree split --prefix=server/app-store HEAD)":refs/heads/claude/app-store
