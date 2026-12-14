# uart-sky130 — 8N1 UART, RTL → GDS on Sky130

A complete, from-scratch **8N1 UART transceiver** taken through the open-source
ASIC flow: **Verilog RTL → simulation → synthesis → place & route → GDSII**,
using **OpenLane 2** and the **SkyWater 130 nm (Sky130) PDK**.

This is a learning/portfolio project built to demonstrate the full digital
implementation flow, not just RTL.

---

## Status

| Check | Tool | Result |
|---|---|---|
| Functional simulation | Icarus Verilog 12.0 | **17/17 checks pass** (8 loopback + 9 RX stress) |
| Lint | Verilator 5.018 (`-Wall`) | **clean, 0 warnings** |
| Synthesis | Yosys 0.52 | **394 cells** (TX 147, RX 247) |
| RTL → GDS | OpenLane 2.3.10 + Sky130 | **GDS generated, 0 DRC / 0 LVS** (see §4) |

The simulation and Verilator lint run in CI on every push via
`.github/workflows/checks.yml`.

---

## 1. What the design does

A UART sends bytes over a single wire, LSB first, framed as:

```
idle  start      data[0] data[1] ... data[7]  stop   idle
 1      0        d0      d1     ...  d7        1      1
        \_______________ 8 data bits _______________/
```

* **Baud rate** is set by `CLKS_PER_BIT` (clock cycles per bit).
* Default: 50 MHz clock / 115200 baud → `CLKS_PER_BIT = 434`.
* The receiver uses a **2-flop synchronizer** (the `rx` line is asynchronous),
  **16× oversampling**, a **2-of-3 majority vote** at 7/16, 8/16 and 9/16 of
  every bit (noise immunity plus start-glitch rejection), and a stop-bit
  framing check.
* `rx_valid` pulses for one clock when a byte is received; `tx_ready` indicates
  the transmitter can accept a new byte.

```
                 ┌──────────────────────────────┐
   tx_data[7:0] ─┤                              │
   tx_start     ─┤            uart_tx           ├─ tx
   tx_ready     ─┤  (9-bit shift, baud counter) │
                 │                              │
                 │            uart_top          │
                 │                              │
                 │            uart_rx           │
   rx           ─┤  (sync → 16x oversample → vote)├─ rx_data[7:0]
                 │                              ├─ rx_valid
                 └──────────────────────────────┘
                          clk, rst
```

### Files

| File | Purpose |
|---|---|
| `rtl/uart_tx.v` | 8N1 transmitter |
| `rtl/uart_rx.v` | 8N1 receiver (synchronizer, 16× oversampling, majority vote) |
| `rtl/uart_top.v` | Top-level wrapper (the ASIC top) |
| `tb/tb_uart.v` | Self-checking loopback + receiver-stress testbench |
| `config.json` | OpenLane 2 design configuration |
| `pin_order.cfg` | Pin placement for the hardened macro |
| `docs/architecture.md` | FSM / timing / design notes |

---

## 2. Repository layout

```
uart-sky130/
├── rtl/
│   ├── uart_top.v
│   ├── uart_tx.v
│   └── uart_rx.v
├── tb/
│   └── tb_uart.v
├── docs/
│   ├── architecture.md
│   └── interview-notes.md
├── scripts/
│   ├── setup-native.sh
│   ├── setup-wsl.sh
│   ├── run-openlane.sh
│   └── openlane_gui.py
├── .github/workflows/
│   └── checks.yml       # simulation + lint CI
├── config.json          # OpenLane 2 configuration
├── pin_order.cfg
├── Makefile
├── LICENSE
└── README.md
```

---

## 3. Quick start

### This machine — native Ubuntu + Nix (recommended)

OpenLane 2 is installed with Nix (no Docker needed).

```bash
# one-time install (already done here):
bash scripts/setup-native.sh

# every session:
cd "/mnt/ldm/Volume2/RTL-to-GDS using OpenLane + Sky130"
make check                # sim + synthesis (fast)
make lint                 # Verilator -Wall
make openlane             # RTL -> GDS with OpenLane 2 + Sky130
make metrics              # headline numbers of the newest run
make wave                 # GTKWave waveform (optional)
```

The GDS lands in `runs/RUN_<timestamp>/final/gds/uart_top.gds`.

View the finished layout in KLayout:

```bash
bash scripts/run-openlane.sh --last-run --flow openinklayout
```

> The Sky130 PDK is downloaded once by `openlane --smoke-test`
> (see `scripts/setup-native.sh`) and cached in the user's home directory.

### How to check the result

| Command | What it proves | What to look for |
|---|---|---|
| `make check` | RTL compiles, 17/17 functional checks, Yosys elaborates | `ALL 17 TESTS PASSED` |
| `make lint` | Verilator `-Wall` is clean | no output, exit code 0 |
| `make openlane` | full RTL → GDS + signoff (DRC, LVS, antenna, STA) | `Flow complete`, `DRC Passed`, `LVS Passed` |
| `make metrics` | headline numbers of the newest run | 566 cells, 0 DRC, 0 LVS |

To audit the signoff yourself, open:

| File | Contents |
|---|---|
| `runs/<RUN>/final/metrics.csv` | every metric: area, timing, power, DRC/LVS counts |
| `runs/<RUN>/final/gds/uart_top.gds` | final layout (open with KLayout) |
| `runs/<RUN>/62-magic-drc/reports/drc_violations.magic.rpt` | Magic DRC report |
| `runs/<RUN>/63-klayout-drc/reports/drc_violations.klayout.json` | KLayout DRC report |
| `runs/<RUN>/68-netgen-lvs/reports/lvs.netgen.rpt` | LVS report |
| `runs/<RUN>/74-misc-reportmanufacturability/manufacturability.rpt` | antenna / manufacturability summary |

A run is green when `final/metrics.csv` has
`magic__drc_error__count,0`, `klayout__drc_error__count,0`,
`design__lvs_error__count,0` and positive `timing__setup__ws` /
`timing__hold__ws` at every corner.

### Option A2 — simulate on Windows (only if not on Linux)

Install [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases)
(portable; contains `iverilog`, `vvp`, `gtkwave`, `yosys`), then from the
project folder:

```powershell
. scripts\env.ps1          # adds iverilog/vvp/yosys/gtkwave to PATH
powershell -ExecutionPolicy Bypass -File scripts\sim.ps1
```

Or manually:

```powershell
iverilog -g2012 -o sim.out -s tb_uart rtl/uart_top.v rtl/uart_tx.v rtl/uart_rx.v tb/tb_uart.v
vvp sim.out
```

Expected output ends with:

```
===== ALL 17 TESTS PASSED =====
```

### Option B — the full flow, Windows (WSL2 + Docker + OpenLane 2)

OpenLane runs on Linux. On Windows it uses **WSL2 + Docker Desktop**.

#### B1. Install WSL2 + Ubuntu

In an **Administrator PowerShell**:

```powershell
wsl --install -d Ubuntu
```

Reboot if prompted, open **Ubuntu** from the Start menu, and create a Linux
username/password.

#### B2. Install Docker Desktop

1. Install [Docker Desktop for Windows](https://www.docker.com/products/docker-desktop/).
2. During install, keep **“Use WSL 2 instead of Hyper-V”** checked.
3. Open Docker Desktop → **Settings**:
   * General → enable **“Start Docker Desktop when you log in”**
   * Resources → WSL Integration → enable integration with your **Ubuntu** distro

Verify from Ubuntu:

```bash
docker run hello-world
```

#### B3. Install OpenLane 2 inside Ubuntu

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y build-essential python3 python3-venv python3-pip \
                    python3-tk curl make git iverilog gtkwave

python3 -m venv ~/openlane-venv
source ~/openlane-venv/bin/activate
pip install --upgrade pip
pip install openlane

# Pulls the OpenLane container and Sky130 PDK, then runs a smoke test.
python3 -m openlane --dockerized --smoke-test
```

> **Disk:** the PDK + container are several GB. Keep ~20 GB free.
> The first run downloads a lot; later runs are fast.

#### B4. Move the project into the Linux filesystem

The flow is **much** faster under `~` than under `/mnt/e`:

```bash
cp -r /mnt/e/projects/uart-sky130 ~/uart-sky130
cd ~/uart-sky130
```

#### B5. Simulate

```bash
make sim        # compile + run the testbench
make wave       # optional: open tb_uart.vcd in GTKWave
```

#### B6. Run RTL → GDS

```bash
source ~/openlane-venv/bin/activate
python3 -m openlane --dockerized config.json
```

> If you installed a `openlane` script on your PATH, `openlane --dockerized config.json`
> is equivalent.

The flow creates `runs/RUN_<timestamp>/`. Key outputs:

| Path | Contents |
|---|---|
| `runs/<RUN>/final/gds/uart_top.gds` | final GDSII |
| `runs/<RUN>/final/metrics.csv` | area, timing, power, DRC/LVS |
| `runs/<RUN>/final/def/` | DEF |
| `runs/<RUN>/final/lef/` | LEF (for macro integration) |
| `runs/<RUN>/final/lib/` | Liberty timing model |
| `runs/<RUN>/final/sdc/` | constraints |

#### B7. View the layout

```bash
python3 -m openlane --dockerized --last-run --flow openinklayout config.json
```

This opens **KLayout**. On Windows 11, WSLg makes the GUI appear automatically.
On Windows 10 you need an X server (e.g. VcXsrv) and `export DISPLAY=:0`.

---

## 4. Capturing results (for your resume)

Open `runs/<RUN>/final/metrics.csv` and record:

| Metric | Where to find it | Your value |
|---|---|---|
| Die area (µm²) | `design__die__area` | **11,503** |
| Std-cell count | `design__instance__count` | **566** |
| Clock period (ns) | `CLOCK_PERIOD` | 20 (50 MHz) |
| Worst setup slack (ns) | `timing__setup__ws` | **+12.53** (met) |
| Worst hold slack (ns) | `timing__hold__ws` | **+0.11** (met) |
| Total power (mW) | `power__total` | **0.482** |
| DRC violations | `magic__drc_error__count` / `klayout__drc_error__count` | **0 / 0** |
| LVS | `design__lvs_error__count` | **0** |

A good resume line looks like:

> **UART ASIC (Sky130)** — Designed an 8N1 UART transceiver in Verilog with a
> 16× oversampling receiver and 2-of-3 majority voting, and took it through the
> full RTL-to-GDS flow with OpenLane/Yosys/OpenROAD. Verified with a
> self-checking loopback + noise/baud-error testbench. Final macro: **566 std
> cells, 11,503 µm², timing clean at 50 MHz (setup slack +12.53 ns, hold
> +0.11 ns), 0 DRC / 0 LVS violations, 0.48 mW.**

---

## 5. Troubleshooting

| Symptom | Fix |
|---|---|
| `openlane: command not found` | Open a new terminal (Nix adds `~/.nix-profile/bin`), or run `nix profile add github:efabless/openlane2` |
| `Syntax Error ... missing Direction at 'Pin'` | `pin_order.cfg` has no comment syntax — only `#N/#S/#E/#W` sections, pin regexes, `@` annotations and `$` virtual pins |
| Flow fails on a path with spaces | Run from a space-free path; this repo's real folder is `RTL-to-GDS-OpenLane-Sky130` (old spaced name is a symlink) |
| PDK missing | `openlane --smoke-test` (downloads Sky130 into `~/.volare`) |
| KLayout window doesn’t open | Linux: check `$DISPLAY`/`$WAYLAND_DISPLAY`; Windows: WSLg or VcXsrv + `export DISPLAY=:0` |
| Flow is very slow on `/mnt/...` | It works here, but an ext4 path (`~/...`) is faster |

---

## 6. Roadmap (make it stronger)

1. ~~**16× oversampling + majority vote** in the receiver (noise immunity).~~ ✅
2. **TX/RX FIFOs** (decouple CPU from the serial line).
3. **AXI4-Lite or APB register interface** (turn it into a real SoC peripheral).
4. **cocotb / UVM testbench** with functional coverage.
5. **Tiny Tapeout** submission of the hardened macro.

---

## 7. License

MIT — see [`LICENSE`](LICENSE).
