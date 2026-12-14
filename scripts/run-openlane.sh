#!/usr/bin/env bash
# =============================================================================
#  run-openlane.sh — run the RTL-to-GDS flow with OpenLane 2 (native Nix)
#
#  Usage:
#    bash scripts/run-openlane.sh                                  # full flow
#    bash scripts/run-openlane.sh --last-run --flow openinklayout  # view GDS
# =============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

# Make the Nix-profile (OpenLane) binaries available.
export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"

if ! command -v openlane >/dev/null 2>&1; then
    echo "ERROR: 'openlane' not found." >&2
    echo "Install it once with: nix profile install github:efabless/openlane2" >&2
    echo "or run: bash scripts/setup-native.sh" >&2
    exit 1
fi

exec openlane "$@" config.json
