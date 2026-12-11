`timescale 1ns/1ps

// Loopback testbench: uart_tx output is wired to uart_rx input.
// Sends several bytes and checks that each one is received correctly.
module uart_tb;

    // Small value so the simulation runs fast.
    // For real hardware use clock_freq / baud_rate (e.g. 434 for 50 MHz, 115200).
    parameter CLKS_PER_BIT = 16;
    parameter CLK_PERIOD   = 10;           // 100 MHz clock in simulation

    reg        clk;
    reg        rst;
    reg        tx_start;
    reg  [7:0] tx_data;
    wire       tx_line;
    wire       tx_busy;
    wire       tx_done;
    wire [7:0] rx_data;
    wire       rx_valid;

    integer errors;
    integer i;

    // Device under test: TX output is looped back to RX input
    uart #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .rst(rst),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx_line), .tx_busy(tx_busy), .tx_done(tx_done),
        .rx(tx_line),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    // Clock generation
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // Send one byte and compare with what the receiver gets
    task send_and_check;
        input [7:0] data;
        begin
            @(posedge clk);
            tx_data  <= data;
            tx_start <= 1'b1;
            @(posedge clk);
            tx_start <= 1'b0;

            @(posedge rx_valid);               // wait for the receiver
            @(posedge clk);

            if (rx_data === data)
                $display("PASS: sent 0x%02h, received 0x%02h", data, rx_data);
            else begin
                $display("FAIL: sent 0x%02h, received 0x%02h", data, rx_data);
                errors = errors + 1;
            end

            wait (!tx_busy);                   // let the transmitter finish
            repeat (4) @(posedge clk);
        end
    endtask

    initial begin
        $dumpfile("uart_tb.vcd");
        $dumpvars(0, uart_tb);

        errors   = 0;
        rst      = 1'b1;
        tx_start = 1'b0;
        tx_data  = 8'h00;
        repeat (5) @(posedge clk);
        rst = 1'b0;
        repeat (5) @(posedge clk);

        // Directed tests
        send_and_check(8'hA5);
        send_and_check(8'h00);
        send_and_check(8'hFF);
        send_and_check(8'h55);
        send_and_check(8'h3C);

        // Random tests
        for (i = 0; i < 20; i = i + 1)
            send_and_check($random);

        if (errors == 0)
            $display("ALL TESTS PASSED");
        else
            $display("%0d TEST(S) FAILED", errors);

        $finish;
    end

    // Safety timeout
    initial begin
        #5_000_000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

endmodule
