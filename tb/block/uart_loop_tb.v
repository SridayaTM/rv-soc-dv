`timescale 1ns/1ps
// Loopback: TX output wired straight into RX. Every byte written to the TX FIFO
// must come out of the RX FIFO unchanged and in order, with no errors flagged.
module uart_loop_tb;
    parameter DIV = 2;
    localparam [15:0] DIV16 = DIV;
    localparam BIT_CLKS = 16 * DIV;
    localparam N = 16;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // TX side
    reg        t_wr = 0;
    reg  [7:0] t_wdata = 0;
    wire [7:0] t_rdata;
    wire       t_full, t_empty, t_pop, tick, txd, busy;
    wire [4:0] t_count;

    baud_gen bg (.clk(clk), .rst_n(rst_n), .en(1'b1), .div(DIV16), .tick(tick));

    sync_fifo #(.DW(8), .AW(4)) txf (
        .clk(clk), .rst_n(rst_n), .wr_en(t_wr), .wdata(t_wdata),
        .rd_en(t_pop), .rdata(t_rdata), .full(t_full), .empty(t_empty), .count(t_count));

    uart_tx tx (
        .clk(clk), .rst_n(rst_n), .en(1'b1), .tick(tick),
        .fifo_empty(t_empty), .fifo_data(t_rdata), .fifo_pop(t_pop),
        .txd(txd), .busy(busy));

    // RX side, line connected directly to txd
    wire       push, frame_err, overrun, r_full, r_empty;
    wire [7:0] r_data, r_rdata;
    wire [4:0] r_count;
    wire       r_pop = !r_empty;

    uart_rx rx (
        .clk(clk), .rst_n(rst_n), .en(1'b1), .tick(tick), .rxd(txd),
        .fifo_full(r_full), .push(push), .data(r_data),
        .frame_err(frame_err), .overrun(overrun));

    sync_fifo #(.DW(8), .AW(4)) rxf (
        .clk(clk), .rst_n(rst_n), .wr_en(push), .wdata(r_data),
        .rd_en(r_pop), .rdata(r_rdata), .full(r_full), .empty(r_empty), .count(r_count));

    reg [7:0] expected [0:N-1];
    reg [7:0] got      [0:N-1];
    integer ngot = 0, nfe = 0, nov = 0, errors = 0;
    always @(posedge clk) begin
        if (r_pop && ngot < N) begin got[ngot] <= r_rdata; ngot <= ngot + 1; end
        if (frame_err) nfe <= nfe + 1;
        if (overrun)   nov <= nov + 1;
    end

    integer i;
    reg [7:0] x;
    initial begin
        x = 8'hA5;
        for (i = 0; i < N; i = i + 1) begin
            expected[i] = x;
            x = {x[6:0], x[7] ^ x[5] ^ x[4] ^ x[3]};
        end

        repeat (5) @(posedge clk);
        @(negedge clk) rst_n = 1;
        @(negedge clk);

        for (i = 0; i < N; i = i + 1) begin
            t_wr = 1; t_wdata = expected[i];
            @(negedge clk);
        end
        t_wr = 0;

        wait (ngot == N);
        repeat (2 * BIT_CLKS) @(posedge clk);

        for (i = 0; i < N; i = i + 1)
            if (got[i] !== expected[i]) begin
                errors = errors + 1;
                $display("  ERROR: byte %0d got %02h expected %02h", i, got[i], expected[i]);
            end
        if (nfe != 0 || nov != 0) begin
            errors = errors + 1;
            $display("  ERROR: frame errors=%0d overruns=%0d", nfe, nov);
        end

        $display("RESULT: %s uart_loopback div=%0d bytes=%0d errors=%0d",
                 (errors == 0) ? "PASS" : "FAIL", DIV, ngot, errors);
        $finish;
    end

    initial begin
        #(N * 14 * BIT_CLKS * 10 + 200000);
        $display("RESULT: FAIL uart_loopback div=%0d timeout got=%0d", DIV, ngot);
        $finish;
    end
endmodule
