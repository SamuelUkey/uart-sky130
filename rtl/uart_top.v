// ============================================================================
//  uart_top.v — 8N1 UART transceiver (TX + RX share the same baud rate)
//
//  Top module used for the OpenLane / Sky130 RTL-to-GDS flow.
//
//  Author: Samuel Ukey
// ============================================================================
`default_nettype none
`timescale 1ns / 1ps

module uart_top #(
    parameter [15:0] CLKS_PER_BIT = 434,
    parameter integer OVERSAMPLE  = 16
) (
    input  wire       clk,
    input  wire       rst,
    // Transmit side
    input  wire [7:0] tx_data,
    input  wire       tx_start,
    output wire       tx_ready,
    output wire       tx_busy,
    output wire       tx,
    // Receive side
    input  wire       rx,
    output wire [7:0] rx_data,
    output wire       rx_valid
);

    uart_tx #(
        .CLKS_PER_BIT (CLKS_PER_BIT)
    ) u_tx (
        .clk      (clk),
        .rst      (rst),
        .tx_start (tx_start),
        .tx_data  (tx_data),
        .tx       (tx),
        .tx_busy  (tx_busy),
        .tx_ready (tx_ready)
    );

    uart_rx #(
        .CLKS_PER_BIT (CLKS_PER_BIT),
        .OVERSAMPLE   (OVERSAMPLE)
    ) u_rx (
        .clk      (clk),
        .rst      (rst),
        .rx       (rx),
        .rx_data  (rx_data),
        .rx_valid (rx_valid)
    );

endmodule

`default_nettype wire
