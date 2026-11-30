// UART transmitter, 8N1.
// Takes bytes from a first-word-fall-through FIFO (fifo_data valid while !fifo_empty).
// Every bit lasts exactly 16 ticks of the 16x oversampling tick. A new frame can
// start on the same tick that ends the previous stop bit, so back-to-back frames
// have no gap.
module uart_tx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    input  wire       tick,
    input  wire       fifo_empty,
    input  wire [7:0] fifo_data,
    output wire       fifo_pop,
    output reg        txd,
    output wire       busy
);
    localparam [1:0] IDLE  = 2'd0,
                     START = 2'd1,
                     DATA  = 2'd2,
                     STOP  = 2'd3;

    reg [1:0] state;
    reg [3:0] os;        // tick counter within one bit, 0..15
    reg [2:0] bit_idx;   // data bit being sent, 0..7
    reg [7:0] shreg;

    wire can_start = en && tick && !fifo_empty &&
                     (state == IDLE || (state == STOP && os == 4'd15));

    assign fifo_pop = can_start;
    assign busy     = (state != IDLE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state   <= IDLE;
            os      <= 4'd0;
            bit_idx <= 3'd0;
            shreg   <= 8'd0;
            txd     <= 1'b1;
        end else if (can_start) begin
            state <= START;
            os    <= 4'd0;
            shreg <= fifo_data;
            txd   <= 1'b0;
        end else if (tick) begin
            case (state)
                START: begin
                    if (os == 4'd15) begin
                        state   <= DATA;
                        os      <= 4'd0;
                        bit_idx <= 3'd0;
                        txd     <= shreg[0];
                    end else begin
                        os <= os + 4'd1;
                    end
                end
                DATA: begin
                    if (os == 4'd15) begin
                        os <= 4'd0;
                        if (bit_idx == 3'd7) begin
                            state <= STOP;
                            txd   <= 1'b1;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                            shreg   <= {1'b0, shreg[7:1]};
                            txd     <= shreg[1];
                        end
                    end else begin
                        os <= os + 4'd1;
                    end
                end
                STOP: begin
                    if (os == 4'd15) state <= IDLE;
                    else             os    <= os + 4'd1;
                end
                default: state <= IDLE;
            endcase
        end
    end

`ifdef FORMAL
    reg f_past_valid = 1'b0;
    always @(posedge clk) f_past_valid <= 1'b1;

    always @(*) if (!f_past_valid) assume(!rst_n);

    // helper: data bits whose period has completed in the current frame (formal only)
    reg [3:0] f_nbits;
    always @(posedge clk) begin
        if (!rst_n) f_nbits <= 4'd0;
        else if (tick) begin
            if (state == START && os == 4'd15)     f_nbits <= 4'd0;
            else if (state == DATA && os == 4'd15) f_nbits <= f_nbits + 4'd1;
        end
    end
    always @(*) if (f_past_valid) begin
        if (state == DATA) assert(f_nbits == {1'b0, bit_idx});
        if (state == STOP) assert(f_nbits == 4'd8);
    end

    always @(*) if (f_past_valid) begin
        // UART-TX-formal: never pop an empty FIFO, only pop on an enabled tick
        assert(!(fifo_pop && fifo_empty));
        assert(!fifo_pop || (en && tick));
        // line idles high, and the start bit is low
        assert((state != IDLE && state != STOP) || txd);
        assert(state != START || !txd);
    end
`endif
endmodule
