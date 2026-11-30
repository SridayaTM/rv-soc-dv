`timescale 1ns/1ps
// Directed test for baud_gen: tick period equals div, and no ticks while disabled.
module baud_gen_tb;
    reg         clk = 0, rst_n = 0, en = 0;
    reg  [15:0] div = 16'd2;
    wire        tick;

    baud_gen dut (.clk(clk), .rst_n(rst_n), .en(en), .div(div), .tick(tick));
    always #5 clk = ~clk;

    integer errors = 0;
    integer cyc = 0;
    integer tick_cnt = 0;
    always @(posedge clk) cyc <= cyc + 1;
    always @(posedge clk) if (tick) tick_cnt <= tick_cnt + 1;

    task check_period(input [15:0] dv);
        integer first, second, k;
        begin
            div = dv; en = 0;
            @(negedge clk); @(negedge clk);
            en = 1;
            @(posedge tick); first = cyc;
            for (k = 0; k < 6; k = k + 1) begin
                @(posedge tick); second = cyc;
                if (second - first != dv) begin
                    errors = errors + 1;
                    $display("  ERROR: div=%0d period=%0d", dv, second - first);
                end
                first = second;
            end
        end
    endtask

    integer ticks_before;
    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk) rst_n = 1;

        check_period(16'd2);
        check_period(16'd3);
        check_period(16'd7);
        check_period(16'd16);

        // disabled: no ticks at all
        en = 0;
        repeat (3) @(posedge clk);
        ticks_before = tick_cnt;
        repeat (60) @(posedge clk);
        if (tick_cnt != ticks_before) begin
            errors = errors + 1;
            $display("  ERROR: ticks seen while disabled");
        end

        $display("RESULT: %s baud_gen_basic errors=%0d", (errors == 0) ? "PASS" : "FAIL", errors);
        $finish;
    end

    initial begin
        #200000;
        $display("RESULT: FAIL baud_gen_basic timeout");
        $finish;
    end
endmodule
