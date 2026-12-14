# UART architecture notes

## 1. Frame format (8N1)

```
          ┌─── start ───┐┌──────────── 8 data bits (LSB first) ────────────┐┌── stop ──┐
 line  ───┘             └─┬───┬───┬───┬───┬───┬───┬───┬───────────────────┘          └───
           0              d0  d1  d2  d3  d4  d5  d6  d7                    1
```

- Idle line = `1`.
- Start bit = `0`.
- Data = 8 bits, least-significant bit first.
- Stop bit = `1`.
- No parity, 1 stop bit.

Bit period = `CLKS_PER_BIT × clk period`.

| Clock | Baud | `CLKS_PER_BIT` | Baud error |
|---|---|---|---|
| 50 MHz | 115200 | 434 | +0.006 % |
| 50 MHz | 9600 | 5208 | +0.006 % |
| 100 MHz | 115200 | 868 | +0.006 % |

The error is `(round(N) − N) / N`; at 0.006 % it is far below the ~2–3 %
budget a UART can tolerate.

## 2. Transmitter FSM

```
        tx_start
 IDLE ───────────► SEND ──(after 10 bit periods)──► IDLE
  tx=1             start bit driven explicitly
                   then shift {stop,data} right,
                   tx = shift[0]
```

- On `tx_start`, drive `tx = 0` (start bit) and load `shift = {1'b1, tx_data}`.
- Every `CLKS_PER_BIT` cycles, shift right (inserting `1` at the top) and
  drive the next bit.
- After the 10th bit (stop), return to IDLE with `tx = 1`.
- `tx_ready = (state == IDLE)`.

Why a shift register instead of separate start/data/stop states? It guarantees
every bit — including start and stop — occupies **exactly** `CLKS_PER_BIT`
cycles, which keeps the baud rate exact.

## 3. Receiver FSM

```
                 start edge
 IDLE ─────────────────────► START ──(majority says low?)──► DATA
  wait for                    oversample                      oversample
  1→0 on rx                   the start bit                   8 data bits
                              │
                              └──(glitch)──► IDLE
 DATA ──(8 bits done)──► STOP ──(stop==1)──► IDLE + rx_valid
                          │
                          └──(stop==0)──► IDLE (framing error, drop byte)
```

1. **Synchronizer.** `rx` is asynchronous, so it passes through two flops
   (`rx_meta → rx_sync`). `rx_prev` keeps the previous `rx_sync` to detect a
   1→0 transition.
2. **Start detection.** In IDLE, a high→low transition starts a bit counter.
3. **16× oversampling.** `CLKS_PER_BIT` clocks make one bit, so the sample
   points are derived directly from the bit period: the receiver latches
   `rx_sync` at **7/16, 8/16 and 9/16** of every bit. With a divide-by-16 clock
   tick that would be the 7th, 8th and 9th tick of the bit, i.e. 16×
   oversampling with no extra clock divider — only three flops.
4. **Majority vote.** The three samples are voted 2-of-3
   (`(a&b) | (b&c) | (a&c)`). One noisy sample cannot flip the received bit.
5. **Start-bit glitch filter.** A short low glitch on an idle line will not win
   the vote on the start bit, so the frame is discarded before any data is
   shifted in.
6. **Stop check.** Vote the stop bit; only a high result produces `rx_valid`.
   Otherwise the byte is dropped (framing error).

The three samples are 4 clocks apart at `CLKS_PER_BIT = 64` and 27 clocks apart
at 434, so the vote also tolerates a few clocks of baud-rate mismatch — the
sample window stays inside the bit for ±2–3 % error across a full frame.


## 4. Interface

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | system clock |
| `rst` | in | 1 | async active-high reset |
| `tx_data` | in | 8 | byte to transmit |
| `tx_start` | in | 1 | one-cycle start pulse |
| `tx_ready` | out | 1 | transmitter idle / ready |
| `tx` | out | 1 | serial output (idle high) |
| `rx` | in | 1 | serial input (idle high) |
| `rx_data` | out | 8 | last received byte |
| `rx_valid` | out | 1 | one-cycle pulse per received byte |

## 5. Parameters

| Parameter | Default | Meaning |
|---|---|---|
| `CLKS_PER_BIT` | 434 | clock cycles per UART bit |
| `OVERSAMPLE` | 16 | receiver samples per bit (even, ≥ 4) |

## 6. Verification plan

The testbench (`tb/tb_uart.v`) runs 17 checks. First it wires `tx` back to `rx`
and sends a set of bytes chosen to exercise every bit pattern:

| Byte | Why |
|---|---|
| `0x00` | all zeros (start + 8 zeros + stop) |
| `0xFF` | all ones |
| `0x55` / `0xAA` | alternating 0101 / 1010 |
| `0x41` | ASCII `A` |
| `0x7E` / `0x81` | MSB/LSB boundaries |
| `0xC3` | mixed pattern |

Then it disconnects the loopback, drives `rx` directly, and stresses the
oversampled receiver:

| Test | Expected |
|---|---|
| Exact baud, `0x5A`, `0xC3` | received intact |
| Baud −1 clock/bit, `0x96` | received intact |
| Baud +1 clock/bit, `0x69` | received intact |
| 3-clock spike mid-bit, `0x77`, `0xEF` | majority vote masks it |
| 2-clock low glitch while idle | no byte (rejected as start bit) |
| Missing stop bit, `0x3C` | no byte (framing error) |
| Good frame after the rejects, `0xA5` | received intact (recovers) |

Each check prints `PASS`/`FAIL` with the byte that was expected and the byte
that came back, so a decode failure is visible directly in the log.


## 7. Known limitations (and how to fix them)

| Limitation | Fix |
|---|---|
| Stop-bit framing error has no “wait for idle” state | Add `S_CLEANUP` that waits for `rx` high |
| No parity / 2 stop bits | Parameterize frame length/parity |
| Only 3 samples per bit (2-of-3 vote) | Increase the vote to 5-of-7 or run a proper digital glitch filter |
| Single-byte, no buffering | Add TX/RX FIFOs |
| No CPU interface | Wrap in an AXI4-Lite or APB slave |

## 8. Why this is a good first ASIC block

- Small enough to route and close timing on a standard cell library.
- Exercises real design concepts: FSMs, counters, shift registers, CDC
  synchronizers, and protocol timing.
- Has an obvious, checkable function (loopback), so verification is meaningful.
- Maps cleanly onto standard cells — no memories, PLLs, or analog macros.
