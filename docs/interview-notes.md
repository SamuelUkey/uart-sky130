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
> a falling start edge, and then samples every bit 16× per bit period. It keeps
> the three samples closest to mid-bit (7/16, 8/16, 9/16) and majority-votes them
> 2-of-3, so a single noisy sample cannot flip a bit. The start bit has to win
> the vote too, which filters short glitches. A stop bit that wins the vote
> produces a one-cycle `rx_valid` pulse with the byte; otherwise the frame is
> dropped as a framing error.

**Q: Why a shift register in the transmitter instead of separate states?**
> It guarantees that the start, every data bit, and the stop bit each last exactly
> `CLKS_PER_BIT` cycles. Separate states are easy to get off-by-one, which shifts
> the baud rate.

**Q: Why do you sample in the middle of a bit?**
> The signal has finite rise/fall time and the receiver's clock is not phase-locked
> to the transmitter. Sampling at the center maximizes margin to both edges, so
> small baud mismatch or jitter doesn't corrupt the bit. With 16× oversampling I
> take three samples around that center and vote, which adds noise margin without
> needing an analog filter.

**Q: Why majority-vote three samples instead of sampling once at the center?**
> A single sample can be corrupted by a noise spike or a metastable event at that
> exact instant. Three samples 1/16 of a bit apart give spatial redundancy: two
> clean samples outvote one bad one. It costs two extra flops and a three-input
> majority gate per receiver, which is cheap at Sky130 area.

**Q: How is the 16× oversampling implemented?**
> No extra clock divider: `CLKS_PER_BIT` is the bit period, so sample points are
> just `CLKS_PER_BIT × {7,8,9} / 16`. I latch `rx_sync` when the bit counter
> equals those values. For the default 434 clocks that is at cycles 189, 217 and
> 244 of the bit. `OVERSAMPLE` is a parameter, so the sample points move
> automatically if the clock or baud changes.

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
> I don't check it at a single instant any more; the start bit goes through the
> same 3-sample majority vote. A short glitch that only covers one or two of the
> sample points loses the vote, so the receiver returns to idle instead of
> receiving a bogus frame.

**Q: How do you detect a framing error?**
> Vote the stop bit. If the majority is not high, the frame is malformed and the
> byte is dropped instead of asserting `rx_valid`.

**Q: What's a limitation, and how would you fix it?**
> After a framing error the receiver returns to idle immediately; a real UART
> waits for the line to go high before accepting a new start. I'd add a cleanup
> state. The receiver also has no FIFO, so a byte can be lost if software doesn't
> read it before the next one arrives.

**Q: How would you add a CPU interface?**
> Wrap the core in an AXI4-Lite or APB slave: a register block with TX data,
> TX start, status, RX data, and an interrupt on `rx_valid`.

---

## Verification

**Q: How did you verify it?**
> A self-checking testbench with 17 checks. First, an 8-vector loopback through the
> real transmitter: `0x00`, `0xFF`, `0x55`, `0xAA`, `0x41`, `0x7E`, `0x81`, `0xC3`.
> Then the receiver is driven directly to stress the oversampling: exact-baud
> bytes, a ±1 clock/bit baud error, 3-clock noise spikes in the middle of a data
> bit, a short idle glitch that must be rejected, and a missing stop bit that must
> produce a framing error. Each result is compared to the expected byte and the
> log shows PASS/FAIL per check.

**Q: Why those loopback test vectors?**
> They exercise all-zeros, all-ones, alternating patterns, and MSB/LSB boundaries,
> which catch bit-order and shift-register bugs.

**Q: How do you know the oversampling actually helps?**
> The noise tests inject a 3-clock spike around the mid-bit sample window. With a
> single mid-bit sample that would flip the bit; with the 2-of-3 vote the byte
> comes back correct. The baud-error tests move the sampling window off center by
> a full clock per bit and the frame still decodes.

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
> synchronizer for the asynchronous RX line, and a 16× oversampling receiver
> with 2-of-3 majority voting for noise immunity. Verified with a self-checking
> loopback and noise/baud-error testbench. Hardened the design through the full
> RTL-to-GDS flow using OpenLane/OpenROAD and the Sky130 PDK; achieved timing
> closure at 50 MHz with 0 DRC and 0 LVS violations (566 std cells, 11,503 µm²,
> 0.48 mW)."
