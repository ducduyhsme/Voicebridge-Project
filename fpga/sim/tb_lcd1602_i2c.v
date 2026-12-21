// ============================================================================
// tb_lcd1602_i2c.v
// Mo phong PCF8574 + HD44780 open-drain de kiem tra:
//   - Case A: LCD o dia chi 0x27 -> lcd_ok=1, lcd_addr_3f=0, hien dung chu boot
//             va chu cap nhat dong "Hello Judge!    " / "VoiceBridge OK  "
//   - Case B: LCD o dia chi 0x3F (NACK 0x27) -> tu dong fallback lcd_addr_3f=1
// ============================================================================
`timescale 1ns / 1ps

module tb_lcd1602_i2c;

    reg clk = 0;
    reg rst = 1;
    always #5 clk = ~clk;

    reg        wr_en = 0;
    reg  [4:0] wr_addr = 0;
    reg  [7:0] wr_data = 8'h20;
    reg        commit = 0;
    wire       lcd_ok, lcd_addr_3f;
    wire       scl_oe, sda_oe;

    tri1 scl;
    tri1 sda;
    assign scl = scl_oe ? 1'b0 : 1'bz;
    assign sda = sda_oe ? 1'b0 : 1'bz;

    reg slave_sda_low = 1'b0;
    assign sda = slave_sda_low ? 1'b0 : 1'bz;

    lcd1602_i2c #(
        .QUARTER_CLKS   (4),
        .POWERUP_CLKS   (20),
        .WAIT_5MS_CLKS  (20),
        .WAIT_3MS_CLKS  (20),
        .WAIT_1MS_CLKS  (20),
        .WAIT_100US_CLKS(10),
        .RETRY_CLKS     (40)
    ) dut (
        .clk(clk), .rst(rst),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data), .commit(commit),
        .lcd_ok(lcd_ok), .lcd_addr_3f(lcd_addr_3f),
        .scl_oe(scl_oe), .sda_oe(sda_oe), .sda_in(sda)
    );

    // ---- Behavioral I2C PCF8574 + HD44780 decoder ----
    reg [6:0] active_addr = 7'h27;
    reg       in_tx = 1'b0;
    integer   bit_pos = 0;
    reg [7:0] rx_sh = 8'd0;
    reg       addr_ok = 1'b0;
    reg       is_data_byte = 1'b0;

    // HD44780 nibble reassembly
    reg       prev_en = 1'b0;
    reg       have_hi = 1'b0;
    reg [3:0] hi_nib = 4'd0;
    reg       in_4bit = 1'b0;
    reg [4:0] ddram_pos = 5'd0;
    reg [7:0] ddram [0:31];
    reg       saw_cmd_28 = 1'b0, saw_cmd_01 = 1'b0, saw_cmd_0c = 1'b0;
    integer   char_wr_cnt = 0;

    task process_pcf8574(input [7:0] p);
        reg [3:0] nib;
        reg       en, rs;
        reg [7:0] full_b;
        begin
            nib = p[7:4];
            en  = p[2];
            rs  = p[0];
            if (prev_en && !en) begin // EN falling edge latches nibble
                if (!in_4bit) begin
                    if (rs == 1'b0 && nib == 4'h2) in_4bit = 1'b1;
                end else if (!have_hi) begin
                    hi_nib  = nib;
                    have_hi = 1'b1;
                end else begin
                    full_b  = {hi_nib, nib};
                    have_hi = 1'b0;
                    if (!rs) begin
                        if (full_b == 8'h28) saw_cmd_28 = 1'b1;
                        if (full_b == 8'h01) saw_cmd_01 = 1'b1;
                        if (full_b == 8'h0C) saw_cmd_0c = 1'b1;
                        if (full_b == 8'h80) ddram_pos  = 5'd0;
                        if (full_b == 8'hC0) ddram_pos  = 5'd16;
                    end else begin
                        ddram[ddram_pos] = full_b;
                        ddram_pos   = ddram_pos + 5'd1;
                        char_wr_cnt = char_wr_cnt + 1;
                    end
                end
            end
            prev_en = en;
        end
    endtask

    always @(negedge sda) begin
        if (scl === 1'b1) begin // START
            in_tx         = 1'b1;
            bit_pos       = 0;
            is_data_byte  = 1'b0;
            addr_ok       = 1'b0;
            slave_sda_low = 1'b0;
        end
    end

    always @(posedge sda) begin
        if (scl === 1'b1) begin // STOP
            in_tx         = 1'b0;
            slave_sda_low = 1'b0;
        end
    end

    always @(posedge scl) begin
        if (in_tx && bit_pos < 8) begin
            rx_sh = {rx_sh[6:0], sda};
            bit_pos = bit_pos + 1;
        end else if (in_tx && bit_pos == 8) begin
            bit_pos = 0;
            if (!is_data_byte) begin
                addr_ok      = (rx_sh[7:1] == active_addr && rx_sh[0] == 1'b0);
                is_data_byte = 1'b1;
            end else if (addr_ok) begin
                process_pcf8574(rx_sh);
            end
        end
    end

    always @(negedge scl) begin
        if (in_tx) begin
            if (bit_pos == 8) begin
                if (!is_data_byte)
                    slave_sda_low = (rx_sh[7:1] == active_addr && rx_sh[0] == 1'b0);
                else
                    slave_sda_low = addr_ok;
            end else begin
                slave_sda_low = 1'b0;
            end
        end else begin
            slave_sda_low = 1'b0;
        end
    end

    task reset_slave_state;
        integer k;
        begin
            in_tx = 0; bit_pos = 0; addr_ok = 0; is_data_byte = 0;
            prev_en = 0; have_hi = 0; in_4bit = 0; ddram_pos = 0;
            saw_cmd_28 = 0; saw_cmd_01 = 0; saw_cmd_0c = 0;
            char_wr_cnt = 0; slave_sda_low = 0;
            for (k = 0; k < 32; k = k + 1) ddram[k] = 8'h20;
        end
    endtask

    task write_lcd_msg(input [255:0] msg);
        integer k;
        begin
            for (k = 0; k < 32; k = k + 1) begin
                @(posedge clk);
                wr_en   <= 1'b1;
                wr_addr <= k[4:0];
                wr_data <= msg[(31 - k)*8 +: 8];
                commit  <= (k == 31);
            end
            @(posedge clk);
            wr_en  <= 1'b0;
            commit <= 1'b0;
        end
    endtask

    integer errors = 0, k;
    localparam [255:0] BOOT_MSG = "VoiceBridge 2026Ready - Basys 3 ";
    localparam [255:0] DYN_MSG  = "Hello Judge!    VoiceBridge OK  ";

    initial begin
        // ---- Case A: 0x27 ----
        active_addr = 7'h27;
        reset_slave_state();
        rst = 1'b1;
        repeat (20) @(posedge clk);
        rst = 1'b0;

        wait (lcd_ok && char_wr_cnt >= 32);
        repeat (200) @(posedge clk);
        if (lcd_addr_3f !== 1'b0) begin errors = errors + 1; $display("LOI Case A: lcd_addr_3f=%b", lcd_addr_3f); end
        if (!saw_cmd_28 || !saw_cmd_01 || !saw_cmd_0c) begin
            errors = errors + 1;
            $display("LOI Case A init cmds: 28=%b 01=%b 0C=%b", saw_cmd_28, saw_cmd_01, saw_cmd_0c);
        end
        for (k = 0; k < 32; k = k + 1) begin
            if (ddram[k] !== BOOT_MSG[(31 - k)*8 +: 8]) begin
                errors = errors + 1;
                $display("LOI Case A boot[%0d]=%c exp %c", k, ddram[k], BOOT_MSG[(31 - k)*8 +: 8]);
            end
        end

        // Dynamic update
        char_wr_cnt = 0;
        write_lcd_msg(DYN_MSG);
        wait (char_wr_cnt >= 32);
        repeat (200) @(posedge clk);
        for (k = 0; k < 32; k = k + 1) begin
            if (ddram[k] !== DYN_MSG[(31 - k)*8 +: 8]) begin
                errors = errors + 1;
                $display("LOI Case A dyn[%0d]=%c exp %c", k, ddram[k], DYN_MSG[(31 - k)*8 +: 8]);
            end
        end

        // ---- Case B: Fallback to 0x3F ----
        active_addr = 7'h3F;
        reset_slave_state();
        rst = 1'b1;
        repeat (20) @(posedge clk);
        rst = 1'b0;

        wait (lcd_ok && char_wr_cnt >= 32);
        repeat (200) @(posedge clk);
        if (lcd_addr_3f !== 1'b1) begin errors = errors + 1; $display("LOI Case B: lcd_addr_3f=%b (mong doi 1)", lcd_addr_3f); end
        for (k = 0; k < 32; k = k + 1) begin
            if (ddram[k] !== BOOT_MSG[(31 - k)*8 +: 8]) begin
                errors = errors + 1;
                $display("LOI Case B boot[%0d]=%c exp %c", k, ddram[k], BOOT_MSG[(31 - k)*8 +: 8]);
            end
        end

        if (errors == 0) $display("PASS: tb_lcd1602_i2c (0x27 init + dynamic update + 0x3F fallback)");
        else             $display("FAIL: tb_lcd1602_i2c %0d loi", errors);
        $finish;
    end

endmodule
