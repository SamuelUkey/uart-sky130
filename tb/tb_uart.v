// ============================================================================
//  tb_uart.v — self-checking testbench for uart_top
//
//  Two kinds of tests:
//
//  1. Loopback: TX is wired back to RX and a set of bytes is sent through the
//     real transmitter, checking bit order and framing end to end.
//
//  2. Standalone receiver: the RX line is driven directly by the testbench so
//     that the 16x oversampling / majority vote can be stressed:
//       - bytes at the exact baud rate
//       - bytes with +/-1 clock of baud error per bit
//       - a 3-clock noise spike near the middle of a data bit
//       - a short glitch on an idle line (must be rejected)
//       - a missing stop bit (framing error, must be rejected)
//
//  CLKS_PER_BIT is reduced from 434 to 64 to keep the simulation fast (the
//  design is parameterized, so the RTL behaviour is identical).
//
//  Run:  iverilog -g2012 -o sim.out -s tb_uart rtl/*.v tb/tb_uart.v && vvp sim.out
// ============================================================================
`timescale 1ns / 1ps

module tb_uart;

    parameter integer CLKS_PER_BIT = 64;

    reg         clk;
    reg         rst;
    reg  [7:0]  tx_data;
    reg         tx_start;
    wire        tx;
    wire        tx_ready;
    wire        rx;
    wire [7:0]  rx_data;
    wire        rx_valid;

    // RX source: 1 = loopback from TX, 0 = driven by the testbench.
    reg         loopback;
    reg         rx_drive;

    assign rx = loopback ? tx : rx_drive;

    integer errors;
    integer checks;
    integer got_valid;

    uart_top #(
        .CLKS_PER_BIT (CLKS_PER_BIT),
        .OVERSAMPLE   (16)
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

    // ---- Wait up to max_clks for a one-cycle rx_valid pulse ---------------
    task wait_for_valid;
        input  integer max_clks;
        output integer seen;
        integer t;
        begin
            seen = 0;
            t    = 0;
            while (seen == 0 && t < max_clks) begin
                @(posedge clk);
                #1;  // let non-blocking assignments settle
                if (rx_valid === 1'b1) seen = 1;
                t = t + 1;
            end
        end
    endtask

    // ---- Expect exactly one good byte -------------------------------------
    task check_valid;
        input [7:0]   expected;
        input [8*28-1:0] label;
        begin
            checks = checks + 1;
            wait_for_valid(3 * CLKS_PER_BIT, got_valid);
            if (got_valid !== 1) begin
                $display("FAIL  %0s: no rx_valid", label);
                errors = errors + 1;
            end else if (rx_data !== expected) begin
                $display("FAIL  %0s: expected 0x%02h, got 0x%02h",
                         label, expected, rx_data);
                errors = errors + 1;
            end else begin
                $display("PASS  %0s: received 0x%02h", label, rx_data);
            end
        end
    endtask

    // ---- Expect no byte at all --------------------------------------------
    task expect_silence;
        input [8*28-1:0] label;
        begin
            checks = checks + 1;
            wait_for_valid(4 * CLKS_PER_BIT, got_valid);
            if (got_valid === 1) begin
                $display("FAIL  %0s: unexpected byte 0x%02h", label, rx_data);
                errors = errors + 1;
            end else begin
                $display("PASS  %0s: rejected", label);
            end
        end
    endtask

    // ---- Loopback: send a byte through TX, check what RX recovers ---------
    task send_and_check;
        input [7:0] data;
        integer timeout;
        begin
            checks = checks + 1;

            // Wait until the transmitter can accept a new byte.
            while (tx_ready !== 1'b1) @(posedge clk);

            @(posedge clk);
            tx_data  <= data;
            tx_start <= 1'b1;
            @(posedge clk);
            tx_start <= 1'b0;

            wait_for_valid(64 * CLKS_PER_BIT, got_valid);
            if (got_valid !== 1) begin
                $display("FAIL  loopback 0x%02h: no rx_valid (timeout)", data);
                errors = errors + 1;
            end else if (rx_data !== data) begin
                $display("FAIL  loopback 0x%02h: received 0x%02h", data, rx_data);
                errors = errors + 1;
            end else begin
                $display("PASS  loopback 0x%02h", data);
            end

            @(posedge clk);
        end
    endtask

    // ---- Drive one 8N1 frame onto the RX line -----------------------------
    //  cpb         : clocks per bit (use != CLKS_PER_BIT to test baud error)
    //  glitch_bit  : index 0..7 to inject a 3-clock noise spike, or -1
    //  stop_bit    : 1 for a valid frame, 0 to create a framing error
    task drive_byte;
        input [7:0]   data;
        input integer cpb;
        input integer glitch_bit;
        input         stop_bit;
        integer b;
        begin
            rx_drive = 1'b0;                       // start bit
            repeat (cpb) @(negedge clk);

            for (b = 0; b < 8; b = b + 1) begin
                if (b == glitch_bit) begin
                    // Spike lands on at most one of the three mid-bit samples
                    // (they are 4 clocks apart), so the vote must mask it.
                    rx_drive = data[b];
                    repeat (cpb / 2 + 1) @(negedge clk);
                    rx_drive = ~data[b];
                    repeat (3) @(negedge clk);
                    rx_drive = data[b];
                    repeat (cpb - (cpb / 2 + 1) - 3) @(negedge clk);
                end else begin
                    rx_drive = data[b];
                    repeat (cpb) @(negedge clk);
                end
            end

            rx_drive = stop_bit;                    // stop bit
            repeat ((3 * cpb) / 4) @(negedge clk);  // return just before rx_valid
            rx_drive = 1'b1;                        // release the line
        end
    endtask

    // ---- Stimulus ---------------------------------------------------------
    initial begin
        $dumpfile("tb_uart.vcd");
        $dumpvars(0, tb_uart);

        errors   = 0;
        checks   = 0;
        tx_start = 1'b0;
        tx_data  = 8'h00;
        rst      = 1'b1;
        loopback = 1'b1;
        rx_drive = 1'b1;

        repeat (5) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        $display("--- Loopback (TX -> RX) ---");
        send_and_check(8'h00);
        send_and_check(8'hFF);
        send_and_check(8'h55);
        send_and_check(8'hAA);
        send_and_check(8'h41); // 'A'
        send_and_check(8'h7E);
        send_and_check(8'h81);
        send_and_check(8'hC3);

        $display("--- Receiver, testbench-driven ---");
        loopback = 1'b0;
        repeat (4) @(posedge clk);

        drive_byte(8'h5A, CLKS_PER_BIT, -1, 1'b1);
        check_valid(8'h5A, "rx exact baud 0x5A");

        drive_byte(8'hC3, CLKS_PER_BIT, -1, 1'b1);
        check_valid(8'hC3, "rx exact baud 0xC3");

        drive_byte(8'h96, CLKS_PER_BIT - 1, -1, 1'b1);
        check_valid(8'h96, "rx baud -1 clk/bit 0x96");

        drive_byte(8'h69, CLKS_PER_BIT + 1, -1, 1'b1);
        check_valid(8'h69, "rx baud +1 clk/bit 0x69");

        drive_byte(8'h77, CLKS_PER_BIT, 3, 1'b1);
        check_valid(8'h77, "rx mid-bit noise 0x77");

        drive_byte(8'hEF, CLKS_PER_BIT, 4, 1'b1);
        check_valid(8'hEF, "rx mid-bit noise 0xEF");

        // Short low glitch on an idle line: must not be taken as a start bit.
        rx_drive = 1'b0;
        repeat (2) @(negedge clk);
        rx_drive = 1'b1;
        expect_silence("rx idle glitch");

        // Missing stop bit: frame must be dropped.
        drive_byte(8'h3C, CLKS_PER_BIT, -1, 1'b0);
        expect_silence("rx framing error");

        // Recover: a good frame after the rejected ones still works.
        repeat (2) @(posedge clk);
        drive_byte(8'hA5, CLKS_PER_BIT, -1, 1'b1);
        check_valid(8'hA5, "rx recovery 0xA5");

        if (errors == 0)
            $display("\n===== ALL %0d TESTS PASSED =====", checks);
        else
            $display("\n===== %0d OF %0d TEST(S) FAILED =====", errors, checks);

        $finish;
    end

    // Global watchdog
    initial begin
        #(200_000 * CLKS_PER_BIT);
        $display("FAIL  global timeout");
        $finish;
    end

endmodule
