// Synchronous FIFO, first-word fall-through, synchronous active-low reset.
module sync_fifo #(
    parameter DW = 8,
    parameter AW = 4                 // depth = 2**AW
) (
    input  wire          clk,
    input  wire          rst_n,
    input  wire          wr_en,
    input  wire [DW-1:0] wdata,
    input  wire          rd_en,
    output wire [DW-1:0] rdata,
    output wire          full,
    output wire          empty,
    output wire [AW:0]   count
);
    reg [DW-1:0] mem [0:(1<<AW)-1];
    reg [AW:0]   wptr, rptr;

    assign count = wptr - rptr;
    assign full  = (count == (1 << AW));
    assign empty = (wptr == rptr);
    assign rdata = mem[rptr[AW-1:0]];

    wire do_wr = wr_en && !full;
    wire do_rd = rd_en && !empty;

    always @(posedge clk) begin
        if (!rst_n) begin
            wptr <= 0;
            rptr <= 0;
        end else begin
            if (do_wr) begin
                mem[wptr[AW-1:0]] <= wdata;
                wptr <= wptr + 1'b1;
            end
            if (do_rd) rptr <= rptr + 1'b1;
        end
    end

`ifdef FORMAL
    reg f_past_valid = 1'b0;
    always @(posedge clk) f_past_valid <= 1'b1;

    // start in reset
    always @(*) if (!f_past_valid) assume(!rst_n);

    // FIFO-001: never overfilled, flags consistent with count
    always @(*) if (f_past_valid) begin
        assert(count <= (1 << AW));
        assert(full  == (count == (1 << AW)));
        assert(empty == (count == 0));
    end

    // count only changes in the way the handshake says it should
    always @(posedge clk) if (f_past_valid && $past(rst_n)) begin
        if ($past(do_wr) && !$past(do_rd)) assert(count == $past(count) + 1);
        if ($past(do_rd) && !$past(do_wr)) assert(count == $past(count) - 1);
        if ($past(wr_en) && $past(full) && !$past(rd_en))
            assert(count == $past(count));    // write when full is ignored
        if ($past(rd_en) && $past(empty) && !$past(wr_en))
            assert(count == $past(count));    // read when empty is ignored
    end
`endif
endmodule
