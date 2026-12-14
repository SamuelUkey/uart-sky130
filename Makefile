# =============================================================================
#  uart-sky130 — simple build targets
#
#  `make sim`      compile + run the self-checking testbench (Icarus Verilog)
#  `make lint`     Verilator -Wall lint of the RTL
#  `make synth`    quick Yosys synthesis + cell statistics
#  `make check`    sim + synth (the fast pre-commit check)
#  `make metrics`  print the headline numbers of the latest OpenLane run
#  `make wave`     open the VCD in GTKWave
#  `make openlane` run the full RTL-to-GDS flow (OpenLane 2)
#  `make clean`    remove build artifacts
# =============================================================================

IVERILOG  ?= iverilog
VVP       ?= vvp
GTKWAVE   ?= gtkwave
YOSYS     ?= yosys
VERILATOR ?= verilator
OPENLANE  ?= openlane

TOP       ?= tb_uart
RTL       := rtl/uart_top.v rtl/uart_tx.v rtl/uart_rx.v

.PHONY: all sim lint synth check metrics wave openlane clean

all: check

sim:
	$(IVERILOG) -g2012 -Wall -o sim.out -s $(TOP) $(RTL) tb/$(TOP).v
	$(VVP) sim.out

lint:
	@command -v $(VERILATOR) >/dev/null 2>&1 || { \
		echo "ERROR: '$(VERILATOR)' not found."; \
		echo "  Ubuntu/Debian: sudo apt install verilator"; \
		echo "  Nix:           nix profile add nixpkgs#verilator"; \
		exit 1; }
	$(VERILATOR) --lint-only -Wall --top-module uart_top $(RTL)

synth:
	$(YOSYS) -p "read_verilog $(RTL); synth -top uart_top; stat"

check: sim synth

metrics:
	@f=$$(ls -d runs/RUN_*/final/metrics.csv 2>/dev/null | sort | tail -1); \
	if [ -z "$$f" ]; then echo "No OpenLane run found; run 'make openlane' first."; exit 1; fi; \
	echo "metrics: $$f"; \
	grep -E '^(design__die__area|design__instance__count|timing__setup__ws|timing__hold__ws|power__total|magic__drc_error__count|klayout__drc_error__count|design__lvs_error__count|design__violations),' "$$f"

wave:
	$(GTKWAVE) tb_uart.vcd &

openlane:
	$(OPENLANE) config.json

clean:
	rm -f sim.out *.vcd
	rm -rf runs
