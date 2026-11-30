// UART with an APB slave register interface.
//
// Register map (byte offsets):
//   0x00 CTRL      RW   [0] TX_EN  [1] RX_EN  [2] LOOPBACK
//   0x04 STATUS    RO   [0] TX_FULL [1] TX_EMPTY [2] RX_EMPTY [3] RX_FULL
//                       [4] FRAME_ERR (sticky) [5] OVERRUN (sticky) [6] TX_BUSY
//   0x08 TXDATA    WO   write pushes a byte into the TX FIFO (ignored when full)
//   0x0C RXDATA    RO   read pops a byte from the RX FIFO (returns 0 when empty)
//   0x10 BAUDDIV   RW   16-bit divider, baud = pclk / (16 * BAUDDIV), reset 27
//   0x14 IRQ_EN    RW   [0] TX_EMPTY  [1] RX_READY  [2] ERROR
//   0x18 IRQ_STAT  W1C  [0] TX_EMPTY  [1] RX_READY  [2] ERROR
//
// IRQ_STAT bits are set by events (TX FIFO becoming empty, a byte received,
// a framing error or overrun) and cleared by writing 1. A set event wins over a
// simultaneous clear. Writing 1 to IRQ_STAT[2] also clears the sticky
// FRAME_ERR / OVERRUN flags in STATUS. irq = |(IRQ_STAT & IRQ_EN).
//
// Zero wait states (pready = 1). Access to an unmapped or unaligned address
// returns 0, has no side effects, and raises pslverr.
module uart_apb (
    input  wire        pclk,
    input  wire        presetn,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [11:0] paddr,
    input  wire [31:0] pwdata,
    output reg  [31:0] prdata,
    output wire        pready,
    output wire        pslverr,
    input  wire        rxd,
    output wire        txd,
    output wire        irq
);
    localparam [11:0] A_CTRL     = 12'h000,
                      A_STATUS   = 12'h004,
                      A_TXDATA   = 12'h008,
                      A_RXDATA   = 12'h00C,
                      A_BAUDDIV  = 12'h010,
                      A_IRQ_EN   = 12'h014,
                      A_IRQ_STAT = 12'h018;

    // ---- declarations ----
    reg  [2:0]  ctrl;
    reg  [15:0] bauddiv;
    reg  [2:0]  irq_en;
    reg  [2:0]  irq_stat;
    reg         st_fe, st_ov;
    reg         tx_empty_q;

    wire        tick;
    wire        t_full, t_empty, t_pop;
    wire [7:0]  t_rdata;
    wire [4:0]  tx_count;
    wire        txd_int, tx_busy;
    wire        rx_push, frame_err, overrun;
    wire [7:0]  rx_data;
    wire        r_full, r_empty;
    wire [7:0]  r_rdata;
    wire [4:0]  rx_count;
    wire        rx_line;

    // ---- APB decode ----
    wire access = psel && penable;
    wire wr     = access && pwrite;
    wire rd     = access && !pwrite;
    wire mapped = (paddr == A_CTRL)    || (paddr == A_STATUS)  || (paddr == A_TXDATA)  ||
                  (paddr == A_RXDATA)  || (paddr == A_BAUDDIV) || (paddr == A_IRQ_EN)  ||
                  (paddr == A_IRQ_STAT);

    assign pready  = 1'b1;
    assign pslverr = access && !mapped;

    wire wr_ctrl    = wr && (paddr == A_CTRL);
    wire wr_bauddiv = wr && (paddr == A_BAUDDIV);
    wire wr_irqen   = wr && (paddr == A_IRQ_EN);
    wire wr_irqstat = wr && (paddr == A_IRQ_STAT);
    wire tx_wr      = wr && (paddr == A_TXDATA);
    wire rx_pop     = rd && (paddr == A_RXDATA) && !r_empty;

    // ---- datapath ----
    baud_gen bg (
        .clk(pclk), .rst_n(presetn), .en(ctrl[0] | ctrl[1]), .div(bauddiv), .tick(tick));

    sync_fifo #(.DW(8), .AW(4)) txf (
        .clk(pclk), .rst_n(presetn), .wr_en(tx_wr), .wdata(pwdata[7:0]),
        .rd_en(t_pop), .rdata(t_rdata), .full(t_full), .empty(t_empty), .count(tx_count));

    uart_tx tx (
        .clk(pclk), .rst_n(presetn), .en(ctrl[0]), .tick(tick),
        .fifo_empty(t_empty), .fifo_data(t_rdata), .fifo_pop(t_pop),
        .txd(txd_int), .busy(tx_busy));

    // loopback: RX listens to TX internally and the TX pin idles high
    assign rx_line = ctrl[2] ? txd_int : rxd;
    assign txd     = ctrl[2] ? 1'b1    : txd_int;

    uart_rx rx (
        .clk(pclk), .rst_n(presetn), .en(ctrl[1]), .tick(tick), .rxd(rx_line),
        .fifo_full(r_full), .push(rx_push), .data(rx_data),
        .frame_err(frame_err), .overrun(overrun));

    sync_fifo #(.DW(8), .AW(4)) rxf (
        .clk(pclk), .rst_n(presetn), .wr_en(rx_push), .wdata(rx_data),
        .rd_en(rx_pop), .rdata(r_rdata), .full(r_full), .empty(r_empty), .count(rx_count));

    // ---- interrupt events ----
    wire ev_tx  = t_empty && !tx_empty_q;      // TX FIFO just became empty
    wire ev_rx  = rx_push;                     // a byte was received
    wire ev_err = frame_err || overrun;
    wire clr_err = wr_irqstat && pwdata[2];

    // ---- registers ----
    always @(posedge pclk) begin
        if (!presetn) begin
            ctrl       <= 3'd0;
            bauddiv    <= 16'd27;
            irq_en     <= 3'd0;
            irq_stat   <= 3'd0;
            st_fe      <= 1'b0;
            st_ov      <= 1'b0;
            tx_empty_q <= 1'b1;
        end else begin
            tx_empty_q <= t_empty;
            if (wr_ctrl)    ctrl    <= pwdata[2:0];
            if (wr_bauddiv) bauddiv <= pwdata[15:0];
            if (wr_irqen)   irq_en  <= pwdata[2:0];
            irq_stat <= (irq_stat & ~({3{wr_irqstat}} & pwdata[2:0])) | {ev_err, ev_rx, ev_tx};
            st_fe    <= (st_fe & ~clr_err) | frame_err;
            st_ov    <= (st_ov & ~clr_err) | overrun;
        end
    end

    assign irq = |(irq_stat & irq_en);

    // ---- read mux ----
    always @(*) begin
        case (paddr)
            A_CTRL:     prdata = {29'd0, ctrl};
            A_STATUS:   prdata = {25'd0, tx_busy, st_ov, st_fe, r_full, r_empty, t_empty, t_full};
            A_RXDATA:   prdata = r_empty ? 32'd0 : {24'd0, r_rdata};
            A_BAUDDIV:  prdata = {16'd0, bauddiv};
            A_IRQ_EN:   prdata = {29'd0, irq_en};
            A_IRQ_STAT: prdata = {29'd0, irq_stat};
            default:    prdata = 32'd0;
        endcase
    end

    // verilator lint_off UNUSEDSIGNAL
    wire unused_ok = &{1'b0, pwdata[31:16], tx_count, rx_count};
    // verilator lint_on UNUSEDSIGNAL
endmodule
