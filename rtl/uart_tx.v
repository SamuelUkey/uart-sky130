// ============================================================================
//  uart_tx.v — 8N1 UART transmitter (LSB first)
//
//  Serializes one byte as: start(0) + 8 data bits + stop(1).
//  The start bit is driven explicitly; a 9-bit shift register holds
//  {stop, data[7:0]} and the current bit is held for CLKS_PER_BIT cycles.
//
//  Author: Samuel Ukey
// ============================================================================
`default_nettype none
`timescale 1ns / 1ps

module uart_tx #(
    // Number of clk cycles per UART bit.
    // 50 MHz / 115200 baud = 434 -> ~0.006% baud error.
    parameter [15:0] CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst,       // asynchronous, active high
    input  wire       tx_start,  // one-cycle pulse to begin a transmission
    input  wire [7:0] tx_data,   // byte to transmit (sampled on tx_start)
    output wire       tx,        // serial output line (idle high)
    output wire       tx_busy,
    output wire       tx_ready
);

    localparam [1:0] S_IDLE  = 2'd0,
                     S_SEND  = 2'd1;

    localparam [15:0] LAST_CLK = CLKS_PER_BIT - 16'd1;

    reg [1:0]  state;
    reg [8:0]  shift;      // {stop, data[7:0]}
    reg [3:0]  bit_idx;    // 0..9
    reg [15:0] clk_cnt;
    reg        tx_reg;

    assign tx       = tx_reg;
    assign tx_busy  = (state != S_IDLE);
    assign tx_ready = (state == S_IDLE);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state   <= S_IDLE;
            shift   <= 9'h1FF;
            bit_idx <= 4'd0;
            clk_cnt <= 16'd0;
            tx_reg  <= 1'b1;
        end else begin
            case (state)
                S_IDLE: begin
                    tx_reg  <= 1'b1;   // idle line high
                    clk_cnt <= 16'd0;
                    bit_idx <= 4'd0;
                    if (tx_start) begin
                        shift  <= {1'b1, tx_data}; // stop, data[7:0]
                        tx_reg <= 1'b0;            // drive start bit
                        state  <= S_SEND;
                    end
                end

                S_SEND: begin
                    if (clk_cnt == LAST_CLK) begin
                        clk_cnt <= 16'd0;
                        shift   <= {1'b1, shift[8:1]};
                        if (bit_idx == 4'd9) begin
                            state  <= S_IDLE;
                            tx_reg <= 1'b1;  // stop bit / idle
                        end else begin
                            tx_reg  <= shift[0];
                            bit_idx <= bit_idx + 4'd1;
                        end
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
