`timescale 1ns/1ps
// Directed test of uart_apb, driven only through APB transactions like a CPU would.
module uart_apb_tb;
    reg         pclk = 0, presetn = 0;
    always #5 pclk = ~pclk;

    reg         psel = 0, penable = 0, pwrite = 0;
    reg  [11:0] paddr = 0;
    reg  [31:0] pwdata = 0;
    wire [31:0] prdata;
    wire        pready, pslverr, txd, irq;
    reg         rxd = 1'b1;

    uart_apb dut (
        .pclk(pclk), .presetn(presetn), .psel(psel), .penable(penable), .pwrite(pwrite),
        .paddr(paddr), .pwdata(pwdata), .prdata(prdata), .pready(pready), .pslverr(pslverr),
        .rxd(rxd), .txd(txd), .irq(irq));

    localparam [11:0] A_CTRL = 12'h000, A_STATUS = 12'h004, A_TXDATA = 12'h008,
                      A_RXDATA = 12'h00C, A_BAUDDIV = 12'h010, A_IRQ_EN = 12'h014,
                      A_IRQ_STAT = 12'h018;

    integer errors = 0;
    reg     last_err;
    reg [31:0] rv;

    task check(input cond, input [8*44-1:0] what);
        begin
            if (!cond) begin
                errors = errors + 1;
                $display("  ERROR: %0s", what);
            end
        end
    endtask

    task apb_write(input [11:0] a, input [31:0] d);
        begin
            @(negedge pclk); psel = 1; pwrite = 1; paddr = a; pwdata = d; penable = 0;
            @(negedge pclk); penable = 1; #1 last_err = pslverr;
            @(negedge pclk); psel = 0; penable = 0; pwrite = 0;
        end
    endtask

    task apb_read(input [11:0] a, output [31:0] d);
        begin
            @(negedge pclk); psel = 1; pwrite = 0; paddr = a; penable = 0;
            @(negedge pclk); penable = 1; #1 d = prdata; last_err = pslverr;
            @(negedge pclk); psel = 0; penable = 0;
        end
    endtask

    // fixed-length wait that does not depend on APB traffic
    task wait_clks(input integer n);
        begin repeat (n) @(posedge pclk); end
    endtask

    // poll STATUS until a bit is set (or cleared), with timeout
    task wait_status(input integer bitn, input val, output ok);
        integer t;
        reg [31:0] s;
        begin
            ok = 0;
            for (t = 0; t < 8000 && !ok; t = t + 1) begin
                apb_read(A_STATUS, s);
                if (s[bitn] == val) ok = 1;
            end
        end
    endtask

    reg [7:0] exb [0:63];
    reg [7:0] x;
    integer i, k;
    reg ok;

    // bit-bang a frame on the external rxd pin (BAUDDIV = 1 -> 16 clocks per bit)
    task send_frame(input [7:0] b, input stop_level);
        integer j;
        begin
            rxd = 1'b0;          wait_clks(16);
            for (j = 0; j < 8; j = j + 1) begin
                rxd = b[j];      wait_clks(16);
            end
            rxd = stop_level;    wait_clks(16);
            rxd = 1'b1;
        end
    endtask

    // loopback must keep the TX pin idle high
    reg pin_err = 0;
    always @(posedge pclk) if (presetn && dut.ctrl[2] && txd !== 1'b1) pin_err <= 1;

    initial begin
        x = 8'hA5;
        for (i = 0; i < 64; i = i + 1) begin
            exb[i] = x;
            x = {x[6:0], x[7] ^ x[5] ^ x[4] ^ x[3]};
        end

        wait_clks(4);
        @(negedge pclk) presetn = 1;
        wait_clks(2);

        // ---------- T0: reset values ----------
        apb_read(A_CTRL, rv);     check(rv == 32'h0, "T0: CTRL resets to 0");
        apb_read(A_STATUS, rv);   check(rv == 32'h6, "T0: STATUS = TX_EMPTY|RX_EMPTY");
        apb_read(A_BAUDDIV, rv);  check(rv == 32'd27, "T0: BAUDDIV resets to 27");
        apb_read(A_IRQ_EN, rv);   check(rv == 32'h0, "T0: IRQ_EN resets to 0");
        apb_read(A_IRQ_STAT, rv); check(rv == 32'h0, "T0: IRQ_STAT resets to 0");
        check(irq === 1'b0, "T0: irq low after reset");

        // ---------- T1: register read/write masks ----------
        apb_write(A_CTRL, 32'hFFFF_FFFF); apb_read(A_CTRL, rv);
        check(rv == 32'h7, "T1: CTRL keeps only 3 bits");
        apb_write(A_CTRL, 32'h0);
        apb_write(A_BAUDDIV, 32'hABCD_1234); apb_read(A_BAUDDIV, rv);
        check(rv == 32'h1234, "T1: BAUDDIV keeps 16 bits");
        apb_write(A_IRQ_EN, 32'hFF); apb_read(A_IRQ_EN, rv);
        check(rv == 32'h7, "T1: IRQ_EN keeps only 3 bits");
        apb_write(A_IRQ_EN, 32'h0);

        // ---------- T2: loopback, interrupts, W1C ----------
        apb_write(A_BAUDDIV, 32'd1);
        apb_write(A_CTRL, 32'h7);                       // loopback + TX + RX
        for (k = 0; k < 8; k = k + 1) apb_write(A_TXDATA, {24'd0, exb[k]});
        k = 0;
        for (i = 0; i < 8; i = i + 1) begin
            wait_status(2, 1'b0, ok);                   // RX_EMPTY clears
            check(ok, "T2: byte arrives");
            apb_read(A_RXDATA, rv);
            check(rv[7:0] == exb[i], "T2: loopback byte value");
        end
        wait_clks(300);
        apb_read(A_STATUS, rv);   check(rv[2] == 1'b1, "T2: RX_EMPTY after drain");
        apb_read(A_IRQ_STAT, rv); check(rv[1:0] == 2'b11, "T2: TX_EMPTY and RX_READY set");
        check(irq === 1'b0, "T2: irq low while IRQ_EN = 0");
        apb_write(A_IRQ_EN, 32'h3);
        wait_clks(2);
        check(irq === 1'b1, "T2: irq high when enabled");
        apb_write(A_IRQ_STAT, 32'h3);                   // write-1-to-clear
        wait_clks(2);
        apb_read(A_IRQ_STAT, rv); check(rv == 32'h0, "T2: W1C cleared the bits");
        check(irq === 1'b0, "T2: irq low after clear");
        apb_write(A_IRQ_EN, 32'h0);

        // ---------- T3: write to a full TX FIFO is ignored ----------
        apb_write(A_CTRL, 32'h0);                       // TX disabled
        for (k = 0; k < 17; k = k + 1) apb_write(A_TXDATA, {24'd0, exb[8 + k]});
        apb_read(A_STATUS, rv);   check(rv[0] == 1'b1, "T3: TX_FULL set after 16 bytes");
        apb_write(A_CTRL, 32'h7);
        wait_status(3, 1'b1, ok); check(ok, "T3: RX_FULL after 16 frames");
        wait_clks(400);
        apb_read(A_STATUS, rv);
        check(rv[3] == 1'b1 && rv[5] == 1'b0, "T3: exactly 16 stored no overrun");
        for (i = 0; i < 16; i = i + 1) begin
            apb_read(A_RXDATA, rv);
            check(rv[7:0] == exb[8 + i], "T3: byte value and order");
        end
        apb_read(A_STATUS, rv);   check(rv[2] == 1'b1, "T3: RX_EMPTY (17th was ignored)");
        apb_write(A_IRQ_STAT, 32'h7);

        // ---------- T4: overrun ----------
        for (k = 0; k < 16; k = k + 1) apb_write(A_TXDATA, {24'd0, exb[30 + k]});
        wait_status(3, 1'b1, ok); check(ok, "T4: RX_FULL");
        wait_clks(400);
        apb_write(A_TXDATA, 32'h0000_00EE);             // one byte too many
        wait_clks(500);
        apb_read(A_STATUS, rv);   check(rv[5] == 1'b1, "T4: OVERRUN flag set");
        apb_read(A_IRQ_STAT, rv); check(rv[2] == 1'b1, "T4: IRQ_STAT ERROR set");
        for (i = 0; i < 16; i = i + 1) begin
            apb_read(A_RXDATA, rv);
            check(rv[7:0] == exb[30 + i], "T4: older bytes intact");
        end
        apb_read(A_RXDATA, rv);   check(rv == 32'h0, "T4: RXDATA reads 0 when empty");
        apb_write(A_IRQ_STAT, 32'h4);
        apb_read(A_STATUS, rv);   check(rv[5] == 1'b0, "T4: W1C cleared OVERRUN flag");
        apb_read(A_IRQ_STAT, rv); check(rv[2] == 1'b0, "T4: ERROR bit cleared");
        apb_write(A_IRQ_STAT, 32'h7);

        // ---------- T5: unmapped and unaligned addresses ----------
        apb_write(A_CTRL, 32'h7);
        apb_write(12'h01C, 32'hDEADBEEF);  check(last_err === 1'b1, "T5: write to 0x01C raises pslverr");
        apb_read(12'h01C, rv);             check(last_err === 1'b1 && rv == 32'h0, "T5: read of 0x01C is 0 with pslverr");
        apb_read(12'h002, rv);             check(last_err === 1'b1, "T5: unaligned address raises pslverr");
        apb_read(A_CTRL, rv);              check(rv == 32'h7 && last_err === 1'b0, "T5: no side effects on CTRL");
        apb_read(A_BAUDDIV, rv);           check(rv == 32'd1, "T5: no side effects on BAUDDIV");

        // ---------- T6: external pin, framing error and good byte ----------
        apb_write(A_CTRL, 32'h3);                       // TX + RX, no loopback
        wait_clks(40);
        send_frame(8'h3C, 1'b0);                        // stop bit low
        wait_clks(64);
        apb_read(A_STATUS, rv);   check(rv[4] == 1'b1, "T6: FRAME_ERR flag set");
        apb_read(A_IRQ_STAT, rv); check(rv[2] == 1'b1, "T6: IRQ_STAT ERROR set");
        check(rv[1] == 1'b0, "T6: bad byte did not raise RX_READY");
        apb_write(A_IRQ_STAT, 32'h7);
        apb_read(A_STATUS, rv);   check(rv[4] == 1'b0 && rv[2] == 1'b1, "T6: flag cleared and no byte stored");
        send_frame(8'h96, 1'b1);
        wait_clks(64);
        apb_read(A_RXDATA, rv);   check(rv[7:0] == 8'h96, "T6: good byte after error");

        check(pin_err == 1'b0, "TX pin stayed high during loopback");

        $display("RESULT: %s uart_apb_basic errors=%0d", (errors == 0) ? "PASS" : "FAIL", errors);
        $finish;
    end

    initial begin
        #(12000000);
        $display("RESULT: FAIL uart_apb_basic timeout");
        $finish;
    end
endmodule
