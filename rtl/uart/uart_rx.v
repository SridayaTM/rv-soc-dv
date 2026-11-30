// UART receiver, 8N1, 16x oversampling.
//
//  - rxd is asynchronous to clk, so it passes through a 2-flop synchronizer.
//  - A start bit is a high-to-low transition seen on consecutive ticks. It is
//    re-checked 8 ticks later (the middle of the bit): if the line is high again
//    it was a glitch and is ignored.
//  - Each data bit is sampled 16 ticks after the previous one (bit centre), LSB first.
//  - The stop bit is sampled at its centre.
//        stop bit low            -> frame_err pulse, byte discarded
//        stop bit high, FIFO full -> overrun pulse, byte discarded
//        stop bit high, room      -> push pulse, byte available on `data`
//  - push / frame_err / overrun are one-cycle registered pulses. `data` is held
//    stable by the shift register for at least 8 ticks after push.
module uart_rx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    input  wire       tick,        // 16x oversampling tick
    input  wire       rxd,         // asynchronous serial input
    input  wire       fifo_full,
    output reg        push,
    output wire [7:0] data,
    output reg        frame_err,
    output reg        overrun
);
    localparam [1:0] IDLE  = 2'd0,
                     START = 2'd1,
                     DATA  = 2'd2,
                     STOP  = 2'd3;

    reg       rxd_s1, rxd_s2;    // synchronizer
    reg       rx_q;              // synchronized line level at the previous tick
    reg [1:0] state;
    reg [3:0] os;                // tick counter
    reg [2:0] bit_idx;
    reg [7:0] shreg;

    assign data = shreg;

    always @(posedge clk) begin
        if (!rst_n) begin
            rxd_s1    <= 1'b1;
            rxd_s2    <= 1'b1;
            rx_q      <= 1'b1;
            state     <= IDLE;
            os        <= 4'd0;
            bit_idx   <= 3'd0;
            shreg     <= 8'd0;
            push      <= 1'b0;
            frame_err <= 1'b0;
            overrun   <= 1'b0;
        end else begin
            rxd_s1    <= rxd;
            rxd_s2    <= rxd_s1;
            push      <= 1'b0;
            frame_err <= 1'b0;
            overrun   <= 1'b0;

            if (tick) begin
                rx_q <= rxd_s2;
                case (state)
                    IDLE: begin
                        if (en && rx_q && !rxd_s2) begin
                            state <= START;
                            os    <= 4'd0;
                        end
                    end
                    START: begin
                        if (os == 4'd7) begin
                            if (rxd_s2) begin
                                state <= IDLE;               // glitch
                            end else begin
                                state   <= DATA;
                                os      <= 4'd0;
                                bit_idx <= 3'd0;
                            end
                        end else begin
                            os <= os + 4'd1;
                        end
                    end
                    DATA: begin
                        if (os == 4'd15) begin
                            shreg <= {rxd_s2, shreg[7:1]};
                            os    <= 4'd0;
                            if (bit_idx == 3'd7) state <= STOP;
                            else                 bit_idx <= bit_idx + 3'd1;
                        end else begin
                            os <= os + 4'd1;
                        end
                    end
                    STOP: begin
                        if (os == 4'd15) begin
                            state <= IDLE;
                            if (!rxd_s2)         frame_err <= 1'b1;
                            else if (fifo_full)  overrun   <= 1'b1;
                            else                 push      <= 1'b1;
                        end else begin
                            os <= os + 4'd1;
                        end
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end

`ifdef FORMAL
    reg f_past_valid = 1'b0;
    always @(posedge clk) f_past_valid <= 1'b1;

    always @(*) if (!f_past_valid) assume(!rst_n);

    // helper: data bits shifted into shreg in the current frame (formal only)
    reg [3:0] f_nbits;
    always @(posedge clk) begin
        if (!rst_n) f_nbits <= 4'd0;
        else if (tick) begin
            if (state == START && os == 4'd7 && !rxd_s2) f_nbits <= 4'd0;
            else if (state == DATA && os == 4'd15)       f_nbits <= f_nbits + 4'd1;
        end
    end
    always @(*) if (f_past_valid) begin
        if (state == DATA) assert(f_nbits == {1'b0, bit_idx});
        if (state == STOP) assert(f_nbits == 4'd8);
    end

    always @(posedge clk) if (f_past_valid && $past(rst_n)) begin
        // outcomes are mutually exclusive
        assert(!(push && frame_err));
        assert(!(push && overrun));
        assert(!(frame_err && overrun));
        // a byte is only pushed when the FIFO had room and the stop bit was high
        if (push) assert(!$past(fifo_full) && $past(rxd_s2));
        // outcomes only happen at the stop-bit centre
        if (push || frame_err || overrun)
            assert($past(state) == STOP && $past(os) == 4'd15 && $past(tick));
        // a frame only starts when enabled
        if (state == START && $past(state) == IDLE) assert($past(en));
    end
`endif
endmodule
