// ============================================================================
// lcd1602_i2c.v
// Dieu khien LCD1602 qua module I2C PCF8574 (3.3V tren Pmod JB1=SCL, JB2=SDA).
// - Tu dong do dia chi 7'h27, neu NACK thi tu chuyen sang 7'h3F.
// - Tu dong phuc hoi bus I2C (9 xung SCL) khi khoi dong hoac sau loi NACK.
// - Double-buffer 32 byte (stage_mem -> disp_mem) de cap nhat man hinh
//   sach se, khong nhap nhay (ghi de tu 0x80 va 0xC0, khong dung lenh 0x01).
// - PCF8574 bit map: {D7, D6, D5, D4, BL=1, EN, RW=0, RS}.
// ============================================================================
module lcd1602_i2c #(
    parameter QUARTER_CLKS   = 250,         // 100 kHz I2C @ 100 MHz clk
    parameter POWERUP_CLKS   = 5_000_000,   // 50 ms
    parameter WAIT_5MS_CLKS  = 500_000,     // 5 ms
    parameter WAIT_3MS_CLKS  = 300_000,     // 3 ms
    parameter WAIT_1MS_CLKS  = 100_000,     // 1 ms
    parameter WAIT_100US_CLKS= 10_000,      // 100 us
    parameter RETRY_CLKS     = 100_000_000  // 1 s khi chua thay LCD
)(
    input  wire       clk,
    input  wire       rst,

    // ---- giao dien ghi buffer tu uart_rx_demux ----
    input  wire       wr_en,
    input  wire [4:0] wr_addr,
    input  wire [7:0] wr_data,
    input  wire       commit,

    // ---- trang thai ----
    output reg        lcd_ok,
    output reg        lcd_addr_3f,

    // ---- chan I2C open-drain ----
    output wire       scl_oe,
    output wire       sda_oe,
    input  wire       sda_in
);

    localparam [6:0] ADDR_27 = 7'h27,
                     ADDR_3F = 7'h3F;

    localparam [3:0] S_PWR_WAIT  = 4'd0,
                     S_RECOVER   = 4'd1,
                     S_REC_WAIT  = 4'd2,
                     S_PROBE     = 4'd3,
                     S_PROBE_W   = 4'd4,
                     S_RETRY_W   = 4'd5,
                     S_INIT_STEP = 4'd6,
                     S_IDLE      = 4'd7,
                     S_PAINT_CMD = 4'd8,
                     S_PAINT_CHR = 4'd9,
                     S_TX_START  = 4'd10,
                     S_TX_WAIT   = 4'd11,
                     S_DELAY     = 4'd12;

    reg [3:0]  state;
    reg [3:0]  ret_state;
    reg [31:0] dly_cnt;
    reg [31:0] post_dly;

    reg [6:0]  i2c_addr;
    reg        try_3f;
    reg        i2c_start;
    reg        i2c_recover;
    reg [7:0]  i2c_data;
    wire       i2c_busy;
    wire       i2c_done;
    wire       i2c_ack_err;

    i2c_master #(
        .QUARTER_CLKS(QUARTER_CLKS)
    ) u_i2c (
        .clk    (clk),
        .rst    (rst),
        .start  (i2c_start),
        .recover(i2c_recover),
        .addr   (i2c_addr),
        .data   (i2c_data),
        .busy   (i2c_busy),
        .done   (i2c_done),
        .ack_err(i2c_ack_err),
        .scl_oe (scl_oe),
        .sda_oe (sda_oe),
        .sda_in (sda_in)
    );

    // ---- double buffer 32 ky tu ----
    reg [7:0] stage_mem [0:31];
    reg [7:0] disp_mem  [0:31];
    reg       dirty;

    integer i;
    task load_boot_text;
        begin
            // Row 0: "VoiceBridge 2026"
            disp_mem[0]  <= "V"; disp_mem[1]  <= "o"; disp_mem[2]  <= "i"; disp_mem[3]  <= "c";
            disp_mem[4]  <= "e"; disp_mem[5]  <= "B"; disp_mem[6]  <= "r"; disp_mem[7]  <= "i";
            disp_mem[8]  <= "d"; disp_mem[9]  <= "g"; disp_mem[10] <= "e"; disp_mem[11] <= " ";
            disp_mem[12] <= "2"; disp_mem[13] <= "0"; disp_mem[14] <= "2"; disp_mem[15] <= "6";
            // Row 1: "Ready - Basys 3 "
            disp_mem[16] <= "R"; disp_mem[17] <= "e"; disp_mem[18] <= "a"; disp_mem[19] <= "d";
            disp_mem[20] <= "y"; disp_mem[21] <= " "; disp_mem[22] <= "-"; disp_mem[23] <= " ";
            disp_mem[24] <= "B"; disp_mem[25] <= "a"; disp_mem[26] <= "s"; disp_mem[27] <= "y";
            disp_mem[28] <= "s"; disp_mem[29] <= " "; disp_mem[30] <= "3"; disp_mem[31] <= " ";
            for (i = 0; i < 32; i = i + 1)
                stage_mem[i] <= 8'h20;
        end
    endtask

    // ---- bo gui byte/nibble toi HD44780 ----
    reg [3:0] cur_nibble;
    reg       cur_rs;
    reg [7:0] cur_byte;
    reg       cur_full_byte;
    reg       nibble_phase;  // 0 = high nibble, 1 = low nibble
    reg [1:0] en_step;       // 0: EN=0 setup, 1: EN=1, 2: EN=0 latch

    reg [3:0] init_idx;
    reg [5:0] paint_idx;     // 0..15 row 0, 16..31 row 1
    reg       paint_row;     // 0 = row 0, 1 = row 1

    // ---- ham gan tham so lenh khoi tao ----
    task start_nibble(input [3:0] nib, input rs, input [31:0] wait_clks, input [3:0] next_s);
        begin
            cur_nibble    <= nib;
            cur_rs        <= rs;
            cur_full_byte <= 1'b0;
            en_step       <= 2'd0;
            post_dly      <= wait_clks;
            ret_state     <= next_s;
            state         <= S_TX_START;
        end
    endtask

    task start_byte(input [7:0] b, input rs, input [31:0] wait_clks, input [3:0] next_s);
        begin
            cur_byte      <= b;
            cur_nibble    <= b[7:4];
            cur_rs        <= rs;
            cur_full_byte <= 1'b1;
            nibble_phase  <= 1'b0;
            en_step       <= 2'd0;
            post_dly      <= wait_clks;
            ret_state     <= next_s;
            state         <= S_TX_START;
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            state         <= S_PWR_WAIT;
            ret_state     <= S_IDLE;
            dly_cnt       <= 32'd0;
            post_dly      <= 32'd0;
            i2c_addr      <= ADDR_27;
            try_3f        <= 1'b0;
            i2c_start     <= 1'b0;
            i2c_recover   <= 1'b0;
            i2c_data      <= 8'h08;
            lcd_ok        <= 1'b0;
            lcd_addr_3f   <= 1'b0;
            dirty         <= 1'b1;
            init_idx      <= 4'd0;
            paint_idx     <= 6'd0;
            paint_row     <= 1'b0;
            cur_nibble    <= 4'd0;
            cur_rs        <= 1'b0;
            cur_byte      <= 8'd0;
            cur_full_byte <= 1'b0;
            nibble_phase  <= 1'b0;
            en_step       <= 2'd0;
            load_boot_text();
        end else begin
            i2c_start   <= 1'b0;
            i2c_recover <= 1'b0;

            // chap nhan ghi buffer moi luc, doc lap voi FSM I2C
            if (wr_en)
                stage_mem[wr_addr] <= wr_data;
            if (commit) begin
                for (i = 0; i < 32; i = i + 1) begin
                    if (wr_en && (wr_addr == i[4:0]))
                        disp_mem[i] <= wr_data;
                    else
                        disp_mem[i] <= stage_mem[i];
                end
                dirty <= 1'b1;
            end

            case (state)
                S_PWR_WAIT: begin
                    if (dly_cnt >= POWERUP_CLKS - 1) begin
                        dly_cnt <= 32'd0;
                        state   <= S_RECOVER;
                    end else begin
                        dly_cnt <= dly_cnt + 32'd1;
                    end
                end

                S_RECOVER: begin
                    i2c_recover <= 1'b1;
                    state       <= S_REC_WAIT;
                end

                S_REC_WAIT: begin
                    if (i2c_done) begin
                        try_3f   <= 1'b0;
                        i2c_addr <= ADDR_27;
                        state    <= S_PROBE;
                    end
                end

                S_PROBE: begin
                    i2c_data  <= 8'h08;   // Backlight ON
                    i2c_start <= 1'b1;
                    state     <= S_PROBE_W;
                end

                S_PROBE_W: begin
                    if (i2c_done) begin
                        if (!i2c_ack_err) begin
                            lcd_ok      <= 1'b1;
                            lcd_addr_3f <= try_3f;
                            init_idx    <= 4'd0;
                            state       <= S_INIT_STEP;
                        end else if (!try_3f) begin
                            try_3f   <= 1'b1;
                            i2c_addr <= ADDR_3F;
                            state    <= S_PROBE;
                        end else begin
                            lcd_ok  <= 1'b0;
                            dly_cnt <= 32'd0;
                            state   <= S_RETRY_W;
                        end
                    end
                end

                S_RETRY_W: begin
                    if (dly_cnt >= RETRY_CLKS - 1) begin
                        dly_cnt <= 32'd0;
                        state   <= S_RECOVER;
                    end else begin
                        dly_cnt <= dly_cnt + 32'd1;
                    end
                end

                S_INIT_STEP: begin
                    case (init_idx)
                        4'd0: begin init_idx <= 4'd1; start_nibble(4'h3, 1'b0, WAIT_5MS_CLKS,   S_INIT_STEP); end
                        4'd1: begin init_idx <= 4'd2; start_nibble(4'h3, 1'b0, WAIT_1MS_CLKS,   S_INIT_STEP); end
                        4'd2: begin init_idx <= 4'd3; start_nibble(4'h3, 1'b0, WAIT_1MS_CLKS,   S_INIT_STEP); end
                        4'd3: begin init_idx <= 4'd4; start_nibble(4'h2, 1'b0, WAIT_1MS_CLKS,   S_INIT_STEP); end
                        4'd4: begin init_idx <= 4'd5; start_byte(8'h28,  1'b0, WAIT_100US_CLKS, S_INIT_STEP); end // 4-bit, 2-line, 5x8
                        4'd5: begin init_idx <= 4'd6; start_byte(8'h08,  1'b0, WAIT_100US_CLKS, S_INIT_STEP); end // display off
                        4'd6: begin init_idx <= 4'd7; start_byte(8'h01,  1'b0, WAIT_3MS_CLKS,   S_INIT_STEP); end // clear display
                        4'd7: begin init_idx <= 4'd8; start_byte(8'h06,  1'b0, WAIT_100US_CLKS, S_INIT_STEP); end // entry mode inc
                        4'd8: begin init_idx <= 4'd9; start_byte(8'h0C,  1'b0, WAIT_100US_CLKS, S_INIT_STEP); end // display on, cursor off
                        default: begin
                            // Ve ngay man hinh hien tai sau khi init xong
                            dirty <= 1'b1;
                            state <= S_IDLE;
                        end
                    endcase
                end

                S_IDLE: begin
                    if (dirty) begin
                        dirty     <= 1'b0;
                        paint_row <= 1'b0;
                        paint_idx <= 6'd0;
                        state     <= S_PAINT_CMD;
                    end
                end

                S_PAINT_CMD: begin
                    if (!paint_row)
                        start_byte(8'h80, 1'b0, WAIT_100US_CLKS, S_PAINT_CHR);
                    else
                        start_byte(8'hC0, 1'b0, WAIT_100US_CLKS, S_PAINT_CHR);
                end

                S_PAINT_CHR: begin
                    if (!paint_row) begin
                        if (paint_idx == 6'd15) begin
                            paint_row <= 1'b1;
                            paint_idx <= 6'd16;
                            start_byte(disp_mem[paint_idx[4:0]], 1'b1, WAIT_100US_CLKS, S_PAINT_CMD);
                        end else begin
                            paint_idx <= paint_idx + 6'd1;
                            start_byte(disp_mem[paint_idx[4:0]], 1'b1, WAIT_100US_CLKS, S_PAINT_CHR);
                        end
                    end else begin
                        if (paint_idx == 6'd31) begin
                            paint_idx <= 6'd0;
                            start_byte(disp_mem[paint_idx[4:0]], 1'b1, WAIT_100US_CLKS, S_IDLE);
                        end else begin
                            paint_idx <= paint_idx + 6'd1;
                            start_byte(disp_mem[paint_idx[4:0]], 1'b1, WAIT_100US_CLKS, S_PAINT_CHR);
                        end
                    end
                end

                S_TX_START: begin
                    // PCF8574: {D7,D6,D5,D4, BL=1, EN, RW=0, RS}
                    i2c_data  <= {cur_nibble, 1'b1, (en_step == 2'd1), 1'b0, cur_rs};
                    i2c_start <= 1'b1;
                    state     <= S_TX_WAIT;
                end

                S_TX_WAIT: begin
                    if (i2c_done) begin
                        if (i2c_ack_err) begin
                            lcd_ok  <= 1'b0;
                            dirty   <= 1'b1;
                            dly_cnt <= 32'd0;
                            state   <= S_RETRY_W;
                        end else if (en_step != 2'd2) begin
                            en_step <= en_step + 2'd1;
                            state   <= S_TX_START;
                        end else if (cur_full_byte && !nibble_phase) begin
                            nibble_phase <= 1'b1;
                            cur_nibble   <= cur_byte[3:0];
                            en_step      <= 2'd0;
                            state        <= S_TX_START;
                        end else if (post_dly != 32'd0) begin
                            dly_cnt <= 32'd0;
                            state   <= S_DELAY;
                        end else begin
                            state <= ret_state;
                        end
                    end
                end

                S_DELAY: begin
                    if (dly_cnt >= post_dly - 1) begin
                        dly_cnt <= 32'd0;
                        state   <= ret_state;
                    end else begin
                        dly_cnt <= dly_cnt + 32'd1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
