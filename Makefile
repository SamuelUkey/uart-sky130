# =============================================================================
#  uart-sky130 — simple build targets
#
#  `make sim`      compile + run the self-checking testbench (Icarus Verilog)
#  `make wave`     open the VCD in GTKWave
#  `make synth`    quick Yosys synthesis + cell statistics
#  `make openlane` run the full RTL-to-GDS flow (OpenLane 2)
#  `make clean`    remove build artifacts
# =============================================================================

IVERILOG ?= iverilog
VVP      ?= vvp
GTKWAVE  ?= gtkwave
YOSYS    ?= yosys
OPENLANE ?= python3 -m openlane

TOP      ?= tb_uart
RTL      := rtl/uart_top.v rtl/uart_tx.v rtl/uart_rx.v

.PHONY: all sim wave synth openlane clean

all: sim

sim:
	$(IVERILOG) -g2012 -Wall -o sim.out -s $(TOP) $(RTL) tb/$(TOP).v
	$(VVP) sim.out

wave:
	$(GTKWAVE) tb_uart.vcd &

synth:
	$(YOSYS) -p "read_verilog $(RTL); synth -top uart_top; stat"

openlane:
	$(OPENLANE) --dockerized config.json

clean:
	rm -f sim.out *.vcd
	rm -rf runs
