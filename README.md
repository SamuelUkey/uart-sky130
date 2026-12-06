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
| Functional simulation | Icarus Verilog 14.0 | **8/8 test vectors pass** |
| Lint | Verilator 5.055 (`-Wall`) | **clean, 0 warnings** |
| Synthesis | Yosys 0.71 | **340 cells** (TX 127, RX 213) |
| RTL → GDS | OpenLane 2 + Sky130 | _pending (needs WSL2 + Docker)_ |

The simulation also runs in CI on every push via
`.github/workflows/sim.yml`.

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
  a **half-bit glitch check** on the start bit, and **mid-bit sampling**.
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
   rx           ─┤  (sync → start → data → stop)├─ rx_data[7:0]
                 │                              ├─ rx_valid
                 └──────────────────────────────┘
                          clk, rst
```

### Files

| File | Purpose |
|---|---|
| `rtl/uart_tx.v` | 8N1 transmitter |
| `rtl/uart_rx.v` | 8N1 receiver (synchronizer + FSM) |
| `rtl/uart_top.v` | Top-level wrapper (the ASIC top) |
| `tb/tb_uart.v` | Self-checking loopback testbench |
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
│   └── architecture.md
├── scripts/
│   ├── setup-wsl.sh
│   └── run-openlane.sh
├── config.json          # OpenLane 2 configuration
├── pin_order.cfg
├── Makefile
└── README.md
```

---

## 3. Quick start

### Option A — simulate on Windows (fastest first step)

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
===== ALL TESTS PASSED =====
```

### Option B — the full flow (WSL2 + Docker + OpenLane 2)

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
| Die area (µm²) | `design__die__area` | |
| Std-cell count | `design__instance__count` | |
| Clock period (ns) | `CLOCK_PERIOD` | 20 |
| Worst setup slack (ns) | `timing__setup__ws` | |
| Worst hold slack (ns) | `timing__hold__ws` | |
| Total power (mW) | `power__total` | |
| DRC violations | `Magic__drc_error__count` / `KLayout__drc_error__count` | target 0 |
| LVS | `design__lvs_error__count` | target 0 |

A good resume line looks like:

> **UART ASIC (Sky130)** — Designed an 8N1 UART transceiver in Verilog and took it
> through the full RTL-to-GDS flow with OpenLane/Yosys/OpenROAD. Verified with a
> self-checking loopback testbench. Final macro: **~X,XXX std cells, XX,XXX µm²,
> timing clean at 50 MHz (WNS +X.XX ns), 0 DRC / 0 LVS violations.**

---

## 5. Troubleshooting

| Symptom | Fix |
|---|---|
| `docker: command not found` / daemon error | Start Docker Desktop; enable WSL integration for Ubuntu; run `docker run hello-world` |
| `openlane: command not found` | `source ~/openlane-venv/bin/activate` |
| Flow is very slow | Move the project from `/mnt/e/...` to `~/` |
| KLayout window doesn’t open | Windows 11: update WSL (`wsl --update`) for WSLg. Windows 10: install VcXsrv, `export DISPLAY=:0` |
| PDK download fails | Check disk space and network; rerun `python3 -m openlane --dockerized --smoke-test` |
| Permission errors on copied files | `sudo chown -R $USER:$USER ~/uart-sky130` |

---

## 6. Roadmap (make it stronger)

1. **16× oversampling + majority vote** in the receiver (noise immunity).
2. **TX/RX FIFOs** (decouple CPU from the serial line).
3. **AXI4-Lite or APB register interface** (turn it into a real SoC peripheral).
4. **cocotb / UVM testbench** with functional coverage.
5. **Tiny Tapeout** submission of the hardened macro.

---

## 7. License

MIT — do whatever you like, attribution appreciated.
