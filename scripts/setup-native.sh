#!/usr/bin/env bash
# =============================================================================
#  setup-native.sh — one-time OpenLane 2 setup on native Linux (Nix)
#
#  Installs Nix (if missing), installs OpenLane 2 from the efabless flake and
#  downloads the Sky130 PDK by running a smoke test.
#
#  Usage:
#    bash scripts/setup-native.sh
# =============================================================================
set -euo pipefail

export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"

# --- 1. Nix -----------------------------------------------------------------
if ! command -v nix >/dev/null 2>&1; then
    echo "==> Nix not found. Installing Determinate Nix with the OpenLane cache..."
    curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
        | sh -s -- install --no-confirm --extra-conf "
extra-substituters = https://openlane.cachix.org
extra-trusted-public-keys = openlane.cachix.org-1:qqdwh+QMNGmZAuyeQJTH9ErW57OWSvdtuwfBKdS254E=
"
    export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"
fi
echo "    Nix: $(nix --version)"

# --- 2. OpenLane 2 ----------------------------------------------------------
echo "==> Installing OpenLane 2 (a few GB, first time only)..."
nix profile add github:efabless/openlane2
echo "    OpenLane: $(openlane --version)"

# --- 3. Sky130 PDK ----------------------------------------------------------
echo "==> Downloading Sky130 PDK via OpenLane smoke test..."
openlane --smoke-test

cat <<'EOF'

============================================================
 OpenLane + Sky130 setup complete.

 New shells: add Nix to PATH (usually automatic) then:

     cd "<this project>"
     make sim                  # iverilog simulation
     make openlane             # RTL -> GDS
     make wave                 # view simulation
     openlane --last-run --flow openinklayout config.json   # view GDS
============================================================
EOF
