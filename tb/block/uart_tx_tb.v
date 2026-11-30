`timescale 1ns/1ps
// Directed test for uart_tx fed from the real sync_fifo.
// A monitor decodes the TXD line independently (it knows nothing about the DUT's
// state machine) and checks: start bit, data bits LSB first, stop bit, the byte
// values, and that back-to-back frames are exactly 10 bit-times apart.
module uart_tx_tb;
    parameter DIV = 2;                       // clocks per 16x tick
    localparam [15:0] DIV16 = DIV;
    localparam BIT_CLKS = 16 * DIV;
    localparam NBYTES = 8;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg        wr_en = 0;
    reg  [7:0] wdata = 0;
    wire [7:0] rdata;
    wire       full, empty, tick, txd, busy, pop;
    wire [4:0] count;

    sync_fifo #(.DW(8), .AW(4)) fifo (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wdata(wdata),
        .rd_en(pop), .rdata(rdata), .full(full), .empty(empty), .count(count));

    baud_gen bg (.clk(clk), .rst_n(rst_n), .en(1'b1), .div(DIV16), .tick(tick));

    uart_tx dut (
        .clk(clk), .rst_n(rst_n), .en(1'b1), .tick(tick),
        .fifo_empty(empty), .fifo_data(rdata), .fifo_pop(pop),
        .txd(txd), .busy(busy));

    reg [7:0] expected [0:NBYTES-1];
    integer errors = 0;
    integer got = 0;
    integer cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    // ---- monitor: decode the line on its own ----
    integer i, k, t_start, t_prev;
    reg [7:0] rx;
    initial begin : monitor
        t_prev = 0;
        wait (rst_n == 1'b1);
        for (k = 0; k < NBYTES; k = k + 1) begin
            @(negedge txd);
            t_start = cyc;
            repeat (BIT_CLKS / 2) @(posedge clk);
            if (txd !== 1'b0) begin
                errors = errors + 1;
                $display("  ERROR: byte %0d start bit not low at centre", k);
            end
            rx = 8'd0;
            for (i = 0; i < 8; i = i + 1) begin
                repeat (BIT_CLKS) @(posedge clk);
                rx[i] = txd;
            end
            repeat (BIT_CLKS) @(posedge clk);
            if (txd !== 1'b1) begin
                errors = errors + 1;
                $display("  ERROR: byte %0d stop bit not high", k);
            end
            if (rx !== expected[k]) begin
                errors = errors + 1;
                $display("  ERROR: byte %0d got %02h expected %02h", k, rx, expected[k]);
            end
            if (k > 0 && (t_start - t_prev) != 10 * BIT_CLKS) begin
                errors = errors + 1;
                $display("  ERROR: byte %0d frame spacing %0d expected %0d",
                         k, t_start - t_prev, 10 * BIT_CLKS);
            end
            t_prev = t_start;
            got = got + 1;
        end
    end

    // ---- stimulus ----
    integer n;
    initial begin
        expected[0] = 8'h55; expected[1] = 8'hA3; expected[2] = 8'h00; expected[3] = 8'hFF;
        expected[4] = 8'h01; expected[5] = 8'h80; expected[6] = 8'h5A; expected[7] = 8'hC3;

        repeat (5) @(posedge clk);
        @(negedge clk) rst_n = 1;
        @(negedge clk);

        for (n = 0; n < NBYTES; n = n + 1) begin
            wr_en = 1; wdata = expected[n];
            @(negedge clk);
        end
        wr_en = 0;

        wait (got == NBYTES);
        repeat (4 * BIT_CLKS) @(posedge clk);

        if (txd !== 1'b1 || busy !== 1'b0 || !empty) begin
            errors = errors + 1;
            $display("  ERROR: line not idle at end (txd=%b busy=%b empty=%b)", txd, busy, empty);
        end

        $display("RESULT: %s uart_tx_basic div=%0d bytes=%0d errors=%0d",
                 (errors == 0) ? "PASS" : "FAIL", DIV, got, errors);
        $finish;
    end

    initial begin
        #(NBYTES * 12 * BIT_CLKS * 10 + 100000);
        $display("RESULT: FAIL uart_tx_basic div=%0d timeout got=%0d", DIV, got);
        $finish;
    end
endmodule
