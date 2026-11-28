module tb;
    reg clk = 0, rst_n = 0, wr_en = 0, rd_en = 0;
    reg  [7:0] wdata = 0;
    wire [7:0] rdata;
    wire full, empty;
    wire [4:0] count;
    integer i, errors = 0;

    sync_fifo #(.DW(8), .AW(4)) dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wdata(wdata),
        .rd_en(rd_en), .rdata(rdata), .full(full), .empty(empty), .count(count));

    always #5 clk = ~clk;

    initial begin
        #22 rst_n = 1;
        @(negedge clk);
        if (!empty) errors = errors + 1;

        for (i = 0; i < 16; i = i + 1) begin          // fill
            wr_en = 1; wdata = i + 8'h10; @(negedge clk);
        end
        wr_en = 0;
        if (!full || count != 16) errors = errors + 1;

        wr_en = 1; wdata = 8'hFF; @(negedge clk);     // write when full: ignored
        wr_en = 0;
        if (count != 16) errors = errors + 1;

        for (i = 0; i < 16; i = i + 1) begin          // drain, check order
            if (rdata !== i + 8'h10) errors = errors + 1;
            rd_en = 1; @(negedge clk);
        end
        rd_en = 0;
        if (!empty || count != 0) errors = errors + 1;

        $display("RESULT: %s fifo_basic errors=%0d", (errors == 0) ? "PASS" : "FAIL", errors);
        $finish;
    end
endmodule
