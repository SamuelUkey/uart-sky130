#!/usr/bin/env bash
# =============================================================================
#  setup-wsl.sh — one-time OpenLane 2 setup inside WSL2 (Ubuntu)
#
#  Prerequisites:
#    * WSL2 + Ubuntu installed  (PowerShell: wsl --install -d Ubuntu)
#    * Docker Desktop installed, WSL integration enabled, Docker running
#
#  Usage:
#    bash scripts/setup-wsl.sh
# =============================================================================
set -euo pipefail

echo "==> Checking Docker..."
if ! command -v docker >/dev/null 2>&1; then
    echo "ERROR: docker not found. Install Docker Desktop and enable WSL integration." >&2
    exit 1
fi
docker run --rm hello-world >/dev/null
echo "    Docker is working."

echo "==> Installing system packages..."
sudo apt-get update
sudo apt-get install -y \
    build-essential python3 python3-venv python3-pip python3-tk \
    curl make git iverilog gtkwave

echo "==> Creating Python virtual environment (~/openlane-venv)..."
if [ ! -d "$HOME/openlane-venv" ]; then
    python3 -m venv "$HOME/openlane-venv"
fi
# shellcheck disable=SC1091
source "$HOME/openlane-venv/bin/activate"

echo "==> Installing/updating OpenLane 2..."
python3 -m pip install --upgrade pip
python3 -m pip install --upgrade openlane

echo "==> Running OpenLane smoke test (downloads container + Sky130 PDK)..."
echo "    This can take a while and needs several GB of disk."
python3 -m openlane --dockerized --smoke-test

cat <<'EOF'

============================================================
 OpenLane setup complete.

 Activate the environment in future shells with:

     source ~/openlane-venv/bin/activate

 Then, from the project directory:

     make sim
     python3 -m openlane --dockerized config.json
============================================================
EOF
