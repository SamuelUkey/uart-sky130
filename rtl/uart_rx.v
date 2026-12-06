// ============================================================================
//  uart_rx.v — 8N1 UART receiver (LSB first, mid-bit sampling)
//
//  - 2-flip-flop synchronizer on the async rx line
//  - falling-edge start-bit detection with a half-bit glitch check
//  - samples each data bit at its center
//  - emits a one-cycle rx_valid pulse with the received byte
//  - discards the frame if the stop bit is not high (framing error)
//
//  Author: Samuel Ukey
// ============================================================================
`default_nettype none
`timescale 1ns / 1ps

module uart_rx #(
    parameter [15:0] CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst,       // asynchronous, active high
    input  wire       rx,        // serial input line (idle high)
    output reg  [7:0] rx_data,
    output reg        rx_valid   // one-cycle pulse when a byte arrives
);

    localparam [15:0] LAST_CLK  = CLKS_PER_BIT - 16'd1;
    localparam [15:0] HALF_LAST = (CLKS_PER_BIT / 16'd2) - 16'd1;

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
                    // Wait half a bit, then confirm the line is still low.
                    if (clk_cnt == HALF_LAST) begin
                        clk_cnt <= 16'd0;
                        if (rx_sync == 1'b0) begin
                            state <= S_DATA;
                        end else begin
                            state <= S_IDLE;  // glitch, not a real start bit
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_DATA: begin
                    // Sample at the center of each data bit (LSB first).
                    if (clk_cnt == LAST_CLK) begin
                        clk_cnt <= 16'd0;
                        shift_reg[bit_idx] <= rx_sync;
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
                    // Sample the stop bit at its center.
                    if (clk_cnt == LAST_CLK) begin
                        clk_cnt <= 16'd0;
                        if (rx_sync == 1'b1) begin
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
