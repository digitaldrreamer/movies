#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 Scripts/package-installer.py "$@"
