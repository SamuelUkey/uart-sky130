#!/usr/bin/env bash
# =============================================================================
#  run-openlane.sh — run the RTL-to-GDS flow with OpenLane 2 (Docker)
#
#  Usage:
#    bash scripts/run-openlane.sh            # full flow
#    bash scripts/run-openlane.sh --last-run --flow openinklayout   # view GDS
# =============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

# Prefer the project virtual environment if it exists.
if [ -f "$HOME/openlane-venv/bin/activate" ]; then
    # shellcheck disable=SC1091
    source "$HOME/openlane-venv/bin/activate"
fi

if ! command -v docker >/dev/null 2>&1; then
    echo "ERROR: docker not found. Start Docker Desktop and enable WSL integration." >&2
    exit 1
fi

python3 -m openlane --dockerized "$@" config.json
