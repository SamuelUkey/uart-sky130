// ============================================================================
//  tb_uart.v — self-checking loopback testbench for uart_top
//
//  TX is wired back to RX. The testbench sends a set of bytes and checks that
//  each one is received intact. CLKS_PER_BIT is reduced to 16 to keep the
//  simulation fast (the design is parameterized, so timing is identical).
//
//  Run:  iverilog -g2012 -o sim.out -s tb_uart rtl/*.v tb/tb_uart.v && vvp sim.out
// ============================================================================
`timescale 1ns / 1ps

module tb_uart;

    parameter integer CLKS_PER_BIT = 16;

    reg         clk;
    reg         rst;
    reg  [7:0]  tx_data;
    reg         tx_start;
    wire        tx;
    wire        tx_ready;
    wire        rx;
    wire [7:0]  rx_data;
    wire        rx_valid;

    integer errors;
    integer i;
    integer timeout;

    // Loopback: transmitter output feeds the receiver input.
    assign rx = tx;

    uart_top #(
        .CLKS_PER_BIT (CLKS_PER_BIT)
    ) dut (
        .clk      (clk),
        .rst      (rst),
        .tx_data  (tx_data),
        .tx_start (tx_start),
        .tx_ready (tx_ready),
        .tx       (tx),
        .rx       (rx),
        .rx_data  (rx_data),
        .rx_valid (rx_valid)
    );

    // 100 MHz simulation clock
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // ---- Send one byte and verify the loopback ----------------------------
    task send_and_check;
        input [7:0] data;
        begin
            // Wait until the transmitter can accept a new byte.
            while (tx_ready !== 1'b1) @(posedge clk);

            @(posedge clk);
            tx_data  <= data;
            tx_start <= 1'b1;
            @(posedge clk);
            tx_start <= 1'b0;

            // Wait for the receiver with a timeout.
            timeout = 0;
            while (rx_valid !== 1'b1 && timeout < 64 * CLKS_PER_BIT) begin
                @(posedge clk);
                timeout = timeout + 1;
            end

            if (rx_valid !== 1'b1) begin
                $display("FAIL  sent 0x%02h  -> no rx_valid (timeout)", data);
                errors = errors + 1;
            end else if (rx_data !== data) begin
                $display("FAIL  sent 0x%02h  -> received 0x%02h", data, rx_data);
                errors = errors + 1;
            end else begin
                $display("PASS  sent 0x%02h  -> received 0x%02h", data, rx_data);
            end

            @(posedge clk);
        end
    endtask

    // ---- Stimulus ---------------------------------------------------------
    initial begin
        $dumpfile("tb_uart.vcd");
        $dumpvars(0, tb_uart);

        errors   = 0;
        tx_start = 1'b0;
        tx_data  = 8'h00;
        rst      = 1'b1;

        repeat (5) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        send_and_check(8'h00);
        send_and_check(8'hFF);
        send_and_check(8'h55);
        send_and_check(8'hAA);
        send_and_check(8'h41); // 'A'
        send_and_check(8'h7E);
        send_and_check(8'h81);
        send_and_check(8'hC3);

        if (errors == 0)
            $display("\n===== ALL TESTS PASSED =====");
        else
            $display("\n===== %0d TEST(S) FAILED =====", errors);

        $finish;
    end

    // Global watchdog
    initial begin
        #(200_000 * CLKS_PER_BIT);
        $display("FAIL  global timeout");
        $finish;
    end

endmodule
