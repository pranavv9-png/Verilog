`timescale 1ns/1ps

// uart.v : UART (8N1) in a single file
// Contains: uart_tx, uart_rx and the top module uart

// ---------------------------------------------------------------
// Transmitter
// ---------------------------------------------------------------
// UART transmitter: 8 data bits, no parity, 1 stop bit (8N1)
// CLKS_PER_BIT = clock frequency / baud rate
// Example: 50 MHz clock, 115200 baud -> 50_000_000 / 115200 = 434
module uart_tx #(
    parameter CLKS_PER_BIT = 434
)(
    input            clk,
    input            rst,        // active-high synchronous reset
    input            tx_start,   // pulse high for one clock to send tx_data
    input      [7:0] tx_data,
    output reg       tx,         // serial output (idles high)
    output reg       tx_busy,    // high while a byte is being sent
    output reg       tx_done     // one-clock pulse when the byte is finished
);

    localparam IDLE  = 2'd0,
               START = 2'd1,
               DATA  = 2'd2,
               STOP  = 2'd3;

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  data_reg;

    always @(posedge clk) begin
        if (rst) begin
            state    <= IDLE;
            tx       <= 1'b1;
            tx_busy  <= 1'b0;
            tx_done  <= 1'b0;
            clk_cnt  <= 16'd0;
            bit_idx  <= 3'd0;
            data_reg <= 8'd0;
        end else begin
            tx_done <= 1'b0;

            case (state)
                IDLE: begin
                    tx      <= 1'b1;
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (tx_start) begin
                        data_reg <= tx_data;
                        tx_busy  <= 1'b1;
                        state    <= START;
                    end else begin
                        tx_busy <= 1'b0;
                    end
                end

                START: begin
                    tx <= 1'b0;                         // start bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 16'd0;
                        state   <= DATA;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                end

                DATA: begin
                    tx <= data_reg[bit_idx];            // LSB first
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 16'd0;
                        if (bit_idx == 3'd7) begin
                            bit_idx <= 3'd0;
                            state   <= STOP;
                        end else
                            bit_idx <= bit_idx + 1'b1;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                end

                STOP: begin
                    tx <= 1'b1;                         // stop bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 16'd0;
                        tx_done <= 1'b1;
                        tx_busy <= 1'b0;
                        state   <= IDLE;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule

// ---------------------------------------------------------------
// Receiver
// ---------------------------------------------------------------
// UART receiver: 8 data bits, no parity, 1 stop bit (8N1)
// CLKS_PER_BIT must match the transmitter.
module uart_rx #(
    parameter CLKS_PER_BIT = 434
)(
    input            clk,
    input            rst,        // active-high synchronous reset
    input            rx,         // serial input
    output reg [7:0] rx_data,    // received byte
    output reg       rx_valid    // one-clock pulse when rx_data is valid
);

    localparam IDLE  = 2'd0,
               START = 2'd1,
               DATA  = 2'd2,
               STOP  = 2'd3;

    // Two-flop synchronizer: rx is asynchronous to clk
    reg rx_meta, rx_sync;
    always @(posedge clk) begin
        rx_meta <= rx;
        rx_sync <= rx_meta;
    end

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;

    always @(posedge clk) begin
        if (rst) begin
            state    <= IDLE;
            clk_cnt  <= 16'd0;
            bit_idx  <= 3'd0;
            rx_data  <= 8'd0;
            rx_valid <= 1'b0;
        end else begin
            rx_valid <= 1'b0;

            case (state)
                IDLE: begin
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (rx_sync == 1'b0)                // falling edge: start bit
                        state <= START;
                end

                START: begin
                    // wait half a bit, then confirm the line is still low
                    if (clk_cnt == (CLKS_PER_BIT - 1) / 2) begin
                        if (rx_sync == 1'b0) begin
                            clk_cnt <= 16'd0;
                            state   <= DATA;
                        end else
                            state <= IDLE;              // false start (glitch)
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                end

                DATA: begin
                    // from here, each count of CLKS_PER_BIT lands mid-bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt          <= 16'd0;
                        rx_data[bit_idx] <= rx_sync;    // LSB first
                        if (bit_idx == 3'd7) begin
                            bit_idx <= 3'd0;
                            state   <= STOP;
                        end else
                            bit_idx <= bit_idx + 1'b1;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                end

                STOP: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        rx_valid <= 1'b1;               // byte complete
                        clk_cnt  <= 16'd0;
                        state    <= IDLE;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule

// ---------------------------------------------------------------
// Top module: transmitter and receiver in one block
// ---------------------------------------------------------------
module uart #(
    parameter CLKS_PER_BIT = 434
)(
    input            clk,
    input            rst,
    // transmit side
    input            tx_start,
    input      [7:0] tx_data,
    output           tx,
    output           tx_busy,
    output           tx_done,
    // receive side
    input            rx,
    output     [7:0] rx_data,
    output           rx_valid
);

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx), .tx_busy(tx_busy), .tx_done(tx_done)
    );

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst),
        .rx(rx),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

endmodule
