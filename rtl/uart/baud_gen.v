// Baud tick generator.
// Produces a one-cycle pulse (tick) every `div` clock cycles while enabled.
// This is the 16x oversampling tick:  baud = clk_freq / (16 * div).
// div == 0 behaves like div == 1 (tick every cycle).
module baud_gen (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        en,
    input  wire [15:0] div,
    output reg         tick
);
    reg  [15:0] cnt;
    wire [15:0] div_m1 = (div == 16'd0) ? 16'd0 : (div - 16'd1);

    always @(posedge clk) begin
        if (!rst_n) begin
            cnt  <= 16'd0;
            tick <= 1'b0;
        end else begin
            tick <= 1'b0;
            if (!en) begin
                cnt <= 16'd0;
            end else if (cnt >= div_m1) begin
                cnt  <= 16'd0;
                tick <= 1'b1;
            end else begin
                cnt <= cnt + 16'd1;
            end
        end
    end
endmodule
