`timescale 1ns/1ps
// Directed test for uart_rx. A bit-banged line (no TX involved) exercises:
//   A. normal frames, each starting at a different phase relative to the tick
//   B. framing error (stop bit low), byte discarded, next frame still received
//   C. glitch shorter than half a bit, ignored
//   D. overrun (FIFO full), byte dropped, earlier bytes intact
module uart_rx_tb;
    parameter DIV = 2;
    localparam [15:0] DIV16 = DIV;
    localparam BIT_CLKS = 16 * DIV;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg rxd = 1'b1;
    reg read_en = 1'b1;

    wire       tick, push, frame_err, overrun;
    wire [7:0] rx_data;
    wire [7:0] f_rdata;
    wire       f_full, f_empty;
    wire [2:0] f_count;
    wire       rd_en = read_en && !f_empty;

    baud_gen bg (.clk(clk), .rst_n(rst_n), .en(1'b1), .div(DIV16), .tick(tick));

    uart_rx dut (
        .clk(clk), .rst_n(rst_n), .en(1'b1), .tick(tick), .rxd(rxd),
        .fifo_full(f_full), .push(push), .data(rx_data),
        .frame_err(frame_err), .overrun(overrun));

    sync_fifo #(.DW(8), .AW(2)) fifo (
        .clk(clk), .rst_n(rst_n), .wr_en(push), .wdata(rx_data),
        .rd_en(rd_en), .rdata(f_rdata), .full(f_full), .empty(f_empty), .count(f_count));

    // ---- bookkeeping ----
    reg [7:0] got [0:63];
    integer ngot = 0, nfe = 0, nov = 0, npush = 0;
    integer errors = 0;
    always @(posedge clk) begin
        if (rd_en)     begin got[ngot] <= f_rdata; ngot <= ngot + 1; end
        if (frame_err) nfe   <= nfe + 1;
        if (overrun)   nov   <= nov + 1;
        if (push)      npush <= npush + 1;
    end

    task check(input cond, input [8*40-1:0] what);
        begin
            if (!cond) begin
                errors = errors + 1;
                $display("  ERROR: %0s", what);
            end
        end
    endtask

    task send_frame(input [7:0] b, input stop_level);
        integer i;
        begin
            rxd = 1'b0;           repeat (BIT_CLKS) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rxd = b[i];       repeat (BIT_CLKS) @(posedge clk);
            end
            rxd = stop_level;     repeat (BIT_CLKS) @(posedge clk);
            rxd = 1'b1;
        end
    endtask

    reg [7:0] dA [0:5];
    reg [7:0] dD [0:4];
    integer k, n0, fe0, ov0, np0;

    initial begin
        dA[0] = 8'h55; dA[1] = 8'hA3; dA[2] = 8'h00; dA[3] = 8'hFF; dA[4] = 8'h01; dA[5] = 8'h80;
        dD[0] = 8'h11; dD[1] = 8'h22; dD[2] = 8'h33; dD[3] = 8'h44; dD[4] = 8'h55;

        repeat (5) @(posedge clk);
        @(negedge clk) rst_n = 1;
        repeat (40) @(posedge clk);

        // ---- A: normal frames, varying phase ----
        for (k = 0; k < 6; k = k + 1) begin
            send_frame(dA[k], 1'b1);
            repeat ((k * 7) % 29) @(posedge clk);
        end
        repeat (4 * BIT_CLKS) @(posedge clk);
        check(ngot == 6, "A: byte count");
        for (k = 0; k < 6; k = k + 1) check(got[k] === dA[k], "A: byte value");
        check(nfe == 0 && nov == 0, "A: no errors flagged");

        // ---- B: framing error, then recovery ----
        n0 = ngot; fe0 = nfe;
        send_frame(8'h3C, 1'b0);
        repeat (2 * BIT_CLKS) @(posedge clk);
        send_frame(8'h96, 1'b1);
        repeat (4 * BIT_CLKS) @(posedge clk);
        check(nfe == fe0 + 1, "B: framing error flagged once");
        check(ngot == n0 + 1, "B: bad byte discarded");
        check(got[n0] === 8'h96, "B: next byte received");

        // ---- C: glitch shorter than half a bit ----
        n0 = ngot; fe0 = nfe;
        rxd = 1'b0; repeat (3 * DIV) @(posedge clk);
        rxd = 1'b1; repeat (2 * BIT_CLKS) @(posedge clk);
        send_frame(8'hC3, 1'b1);
        repeat (4 * BIT_CLKS) @(posedge clk);
        check(ngot == n0 + 1, "C: glitch produced no byte");
        check(got[n0] === 8'hC3, "C: byte after glitch");
        check(nfe == fe0, "C: glitch is not a framing error");

        // ---- D: overrun ----
        n0 = ngot; ov0 = nov; np0 = npush;
        read_en = 1'b0;
        for (k = 0; k < 5; k = k + 1) begin
            send_frame(dD[k], 1'b1);
            repeat ((k * 7) % 29) @(posedge clk);
        end
        repeat (4 * BIT_CLKS) @(posedge clk);
        check(nov == ov0 + 1, "D: overrun flagged once");
        check(npush == np0 + 4, "D: four bytes stored");
        check(f_full === 1'b1, "D: FIFO full");
        read_en = 1'b1;
        repeat (20) @(posedge clk);
        check(ngot == n0 + 4, "D: four bytes read back");
        for (k = 0; k < 4; k = k + 1) check(got[n0 + k] === dD[k], "D: stored byte value");

        $display("RESULT: %s uart_rx_basic div=%0d bytes=%0d errors=%0d",
                 (errors == 0) ? "PASS" : "FAIL", DIV, ngot, errors);
        $finish;
    end

    initial begin
        #(60 * 12 * BIT_CLKS * 10 + 200000);
        $display("RESULT: FAIL uart_rx_basic div=%0d timeout", DIV);
        $finish;
    end
endmodule
