// ============================================================================
//  uart_rx.v — 8N1 UART receiver (LSB first, 16x oversampling)
//
//  - 2-flip-flop synchronizer on the async rx line
//  - falling-edge start-bit detection
//  - every bit is sampled 16x per bit period; the three samples closest to
//    mid-bit (7/16, 8/16 and 9/16) are majority-voted, so a single noisy
//    sample cannot flip a bit
//  - the start bit must win the majority vote too, which rejects short
//    glitches on an otherwise idle line
//  - emits a one-cycle rx_valid pulse with the received byte
//  - discards the frame if the stop bit is not high (framing error)
//
//  Oversampling factor is a parameter (must be even and >= 4). The sampling
//  tick is derived from CLKS_PER_BIT, so no clock divider is needed:
//  sample k of a bit is taken at k/OVERSAMPLE of the bit period.
//
//  Author: Samuel Ukey
// ============================================================================
`default_nettype none
`timescale 1ns / 1ps

module uart_rx #(
    parameter [15:0] CLKS_PER_BIT = 434,
    parameter integer OVERSAMPLE  = 16
) (
    input  wire       clk,
    input  wire       rst,       // asynchronous, active high
    input  wire       rx,        // serial input line (idle high)
    output reg  [7:0] rx_data,
    output reg        rx_valid   // one-cycle pulse when a byte arrives
);

    localparam [15:0] LAST_CLK = CLKS_PER_BIT - 16'd1;

    // Three sample points around the middle of every bit: 7/16, 8/16, 9/16
    // for the default 16x oversampling.
    localparam integer HALF_OS   = OVERSAMPLE / 2;
    localparam integer SMP_LO_I  = (CLKS_PER_BIT * (HALF_OS - 1)) / OVERSAMPLE;
    localparam integer SMP_MID_I = (CLKS_PER_BIT *  HALF_OS     ) / OVERSAMPLE;
    localparam integer SMP_HI_I  = (CLKS_PER_BIT * (HALF_OS + 1)) / OVERSAMPLE;
    localparam [15:0]  SMP_LO    = SMP_LO_I[15:0];
    localparam [15:0]  SMP_MID   = SMP_MID_I[15:0];
    localparam [15:0]  SMP_HI    = SMP_HI_I[15:0];

    localparam [1:0] S_IDLE  = 2'd0,
                     S_START = 2'd1,
                     S_DATA  = 2'd2,
                     S_STOP  = 2'd3;

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  shift_reg;

    // Synchronizer flops
    reg rx_meta, rx_sync, rx_prev;

    // The three mid-bit samples of the bit currently being received.
    reg smp_lo, smp_mid, smp_hi;

    // Majority vote of the three samples (2-of-3).
    wire bit_vote = (smp_lo & smp_mid) | (smp_mid & smp_hi) | (smp_lo & smp_hi);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
            rx_prev <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
            rx_prev <= rx_sync;
        end
    end

    // Oversampling: latch rx_sync at 7/16, 8/16 and 9/16 of every bit period.
    // clk_cnt is held at 0 in IDLE, so these comparisons cannot fire there.
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            smp_lo  <= 1'b1;
            smp_mid <= 1'b1;
            smp_hi  <= 1'b1;
        end else begin
            if (clk_cnt == SMP_LO)  smp_lo  <= rx_sync;
            if (clk_cnt == SMP_MID) smp_mid <= rx_sync;
            if (clk_cnt == SMP_HI)  smp_hi  <= rx_sync;
        end
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state     <= S_IDLE;
            clk_cnt   <= 16'd0;
            bit_idx   <= 3'd0;
            shift_reg <= 8'h00;
            rx_data   <= 8'h00;
            rx_valid  <= 1'b0;
        end else begin
            rx_valid <= 1'b0;  // default: pulse only when a frame completes

            case (state)
                S_IDLE: begin
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (rx_prev == 1'b1 && rx_sync == 1'b0) begin
                        state <= S_START;
                    end
                end

                S_START: begin
                    // Wait out the start bit; the 2-of-3 vote must say "low".
                    if (clk_cnt == LAST_CLK) begin
                        clk_cnt <= 16'd0;
                        if (bit_vote) begin
                            state <= S_IDLE;  // glitch, not a real start bit
                        end else begin
                            state <= S_DATA;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_DATA: begin
                    // Vote the middle of the bit; LSB first.
                    if (clk_cnt == LAST_CLK) begin
                        clk_cnt <= 16'd0;
                        shift_reg[bit_idx] <= bit_vote;
                        if (bit_idx == 3'd7) begin
                            state <= S_STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_STOP: begin
                    // Vote the stop bit; must be high or the frame is dropped.
                    if (clk_cnt == LAST_CLK) begin
                        clk_cnt <= 16'd0;
                        if (bit_vote) begin
                            rx_data  <= shift_reg;
                            rx_valid <= 1'b1;
                        end
                        state <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
