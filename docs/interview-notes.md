# Interview notes — defending the UART project

These are the questions a silicon / digital-design interviewer is likely to ask
about this project, with concise answers. Practice saying them out loud.

---

## RTL & digital design

**Q: Walk me through the design.**
> It's an 8N1 UART transceiver. The transmitter drives an explicit start bit,
> then shifts out a 9-bit register `{stop, data[7:0]}` one bit every
> `CLKS_PER_BIT` clocks.
> The receiver synchronizes the asynchronous `rx` line through two flops, detects
> a falling start edge, checks the start bit at half a bit time (glitch filter),
> then samples each of the 8 data bits at its center. A valid high stop bit
> produces a one-cycle `rx_valid` pulse with the byte.

**Q: Why a shift register in the transmitter instead of separate states?**
> It guarantees that the start, every data bit, and the stop bit each last exactly
> `CLKS_PER_BIT` cycles. Separate states are easy to get off-by-one, which shifts
> the baud rate.

**Q: Why do you sample in the middle of a bit?**
> The signal has finite rise/fall time and the receiver's clock is not phase-locked
> to the transmitter. Sampling at the center maximizes margin to both edges, so
> small baud mismatch or jitter doesn't corrupt the bit.

**Q: How did you choose `CLKS_PER_BIT`?**
> `CLKS_PER_BIT = round(clk_freq / baud)`. At 50 MHz and 115200 baud that's 434,
> which is a +0.006% baud error — far inside the ~2–3% a UART tolerates.

**Q: Why the 2-flop synchronizer?**
> `rx` comes from outside the clock domain and can change on any clock edge. The
> first flop can go metastable; the second gives the metastability almost a full
> clock to resolve before the value is used. It does not eliminate metastability,
> it makes the probability of failure negligible (MTBF).

**Q: Is there a clock-domain crossing in this design?**
> Yes, the `rx` input is asynchronous. That's the only CDC; the rest of the design
> is single-clock. The TX side is purely synchronous.

**Q: Why check the start bit at half a bit?**
> It rejects a short glitch that briefly pulls the line low. If the line is low
> half a bit later, it's a real start bit; if it's high again, we return to idle.

**Q: How do you detect a framing error?**
> Sample the stop bit at its center. If it's not high, the frame is malformed and
> the byte is dropped instead of asserting `rx_valid`.

**Q: What's a limitation, and how would you fix it?**
> After a framing error the receiver returns to idle immediately; a real UART
> waits for the line to go high before accepting a new start. I'd add a cleanup
> state. I'd also move to 16× oversampling with majority voting for noise immunity.

**Q: How would you add a CPU interface?**
> Wrap the core in an AXI4-Lite or APB slave: a register block with TX data,
> TX start, status, RX data, and an interrupt on `rx_valid`.

---

## Verification

**Q: How did you verify it?**
> A self-checking loopback testbench: `tx` is wired to `rx`, and the test sends
> bytes chosen to hit every bit pattern (`0x00`, `0xFF`, `0x55`, `0xAA`, `0x41`,
> `0x7E`, `0x81`, `0xC3`). Each result is compared to the sent value; the
> testbench reports PASS/FAIL per byte and a final summary.

**Q: Why those test vectors?**
> They exercise all-zeros, all-ones, alternating patterns, and MSB/LSB boundaries,
> which catch bit-order and shift-register bugs.

**Q: How would you measure coverage?**
> Add functional coverage on the 256 possible bytes, plus toggle coverage on the
> data/control ports. For a stronger portfolio, rebuild this in cocotb or UVM
> with a driver, monitor, scoreboard, and assertions.

**Q: Simulation passed — does that mean the chip works?**
> No. Simulation checks function, not timing or physical realizability. Static
> timing analysis, DRC, LVS, and antenna checks are separate signoff steps.

---

## Physical design / ASIC flow

**Q: What does OpenLane do?**
> It orchestrates the open-source RTL-to-GDS flow: lint, synthesis (Yosys),
> floorplanning, placement, clock-tree synthesis, routing (OpenROAD), and signoff
> (STA, DRC, LVS, antenna) on the Sky130 PDK.

**Q: What files come out?**
> GDSII (the layout), DEF, LEF (for macro integration), Liberty timing model, SDC
> constraints, and a metrics report with area, timing, and power.

**Q: What are setup and hold?**
> Setup: data must arrive at a flop some time before the clock edge. Hold: data
> must stay stable for some time after the edge. Violations mean the flop can
> capture the wrong value.

**Q: What are WNS and TNS?**
> Worst Negative Slack is the worst timing violation across all paths; Total
> Negative Slack sums all violations. Zero/positive means the design meets the
> clock period.

**Q: What is DRC?**
> Design Rule Checking — the foundry's geometric rules (minimum spacing, width,
> enclosure) that make the layout manufacturable. Target is zero violations.

**Q: What is LVS?**
> Layout Versus Schematic — extracts the netlist from the layout and compares it
> to the RTL-synthesized netlist. It catches shorts, opens, and missing devices.

**Q: What is the antenna effect?**
> Long metal connected to a gate can collect charge during fabrication and damage
> the thin gate oxide. OpenLane fixes it by inserting antenna diodes.

**Q: What are PVT corners?**
> Process, Voltage, Temperature extremes. You sign off across slow/slow at low
> voltage and high temperature (setup worst case) and fast/fast at high voltage
> and low temperature (hold worst case).

**Q: What is a standard cell?**
> A pre-designed, pre-characterized logic gate (NAND, flop, buffer) from a library.
> Synthesis maps your RTL onto these cells; place & route positions and wires them.

**Q: Why does the clock period matter to area/power?**
> A tighter period forces bigger cells and more buffering to meet timing, which
> increases area and power. There's a performance–area–power tradeoff.

---

## Resume framing

> "Designed an 8N1 UART transceiver in Verilog — FSM-based TX/RX, a 2-flop
> synchronizer for the asynchronous RX line, and mid-bit sampling. Verified with a
> self-checking loopback testbench. Hardened the design through the full
> RTL-to-GDS flow using OpenLane/OpenROAD and the Sky130 PDK; achieved timing
> closure at 50 MHz with 0 DRC and 0 LVS violations."

Fill in the real numbers from `runs/<RUN>/final/metrics.csv` before you say it.
