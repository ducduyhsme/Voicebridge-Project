// ============================================================================
// voicebridge_top.v
// Top module VoiceBridge Chip Challenge 2026 (Vong 1: Viet -> Anh) tren Basys 3
//
//   - INMP441  (Pmod JA hang tren) -> I2S -> UART 2 Mbaud -> Python Server
//   - Python   -> UART 2 Mbaud -> BRAM FIFO -> I2S -> MAX98357A (Pmod JA duoi)
//   - Python   -> UART 0x7E -> Double-buffer -> I2C -> LCD1602 3.3V (Pmod JB)
//   - Python   -> UART 0x7C/0x7B -> LED 7 doan (trang thai / do tre)
//   - Nut bam & cong tac (btnU/D/L/R, sw[3:0]) chong rung -> telemetry UART
//
//   btnC : Reset he thong
//   btnU : Giu de noi (PTT)
//   btnD : Bat/tat ghi am (Toggle)
//   btnL : Doi chieu dich (VI->EN / EN->VI)
//   btnR : Phat lai cau vua dich
//   sw0  : Chon kenh mic (0=trai, 1=phai)
//   sw1  : 0=PTT nut bam, 1=Tu dong VAD (+5 diem cong)
//   sw2  : 0=VI->EN, 1=EN->VI
//   sw3  : 1=Bat loc nhieu DSP
//
//   LED0..6  : Muc am mic (VU meter)
//   LED7     : Dang ghi am / Listening
//   LED8..14 : Muc am loa (VU meter)
//   LED15    : LCD1602 I2C da ket noi OK
// ============================================================================
module voicebridge_top #(
    parameter CLKS_PER_BIT   = 50,
    parameter DEBOUNCE_MAX   = 1_000_000,
    parameter HB0_CLKS       = 10_000_000,
    parameter HB1_CLKS       = 50_000_000,
    parameter I2C_QUARTER    = 250,
    parameter LCD_POWERUP    = 5_000_000,
    parameter LCD_WAIT_5MS   = 500_000,
    parameter LCD_WAIT_3MS   = 300_000,
    parameter LCD_WAIT_1MS   = 100_000,
    parameter LCD_WAIT_100US = 10_000,
    parameter LCD_RETRY      = 100_000_000
)(
    input  wire        clk,       // 100 MHz, W5
    input  wire        btnC,      // Reset
    input  wire        btnU,      // PTT hold
    input  wire        btnD,      // Toggle record
    input  wire        btnL,      // Swap direction
    input  wire        btnR,      // Replay
    input  wire [3:0]  sw,        // sw[0]=L/R, sw[1]=VAD, sw[2]=dir, sw[3]=NR

    // INMP441 - Pmod JA hang tren
    output wire        mic_sck,   // JA1 (J1)
    output wire        mic_ws,    // JA2 (L2)
    input  wire        mic_sd,    // JA3 (J2)
    output wire        mic_lr,    // JA4 (G2)

    // MAX98357A - Pmod JA hang duoi
    output wire        amp_bclk,  // JA7 (H1)
    output wire        amp_lrc,   // JA8 (K2)
    output wire        amp_din,   // JA9 (H2)
    output wire        amp_sd,    // JA10 (G3)

    // LCD1602 I2C 3.3V - Pmod JB
    inout  wire        lcd_scl,   // JB1 (A14)
    inout  wire        lcd_sda,   // JB2 (A16)

    // USB-UART (FT2232)
    output wire        RsTx,      // A18 (FPGA -> laptop)
    input  wire        RsRx,      // B18 (laptop -> FPGA)

    // LED va LED 7 doan
    output wire [15:0] led,
    output wire [6:0]  seg,
    output wire        dp,
    output wire [3:0]  an
);

    // ---- dong bo reset ----
    reg [1:0] rst_sync = 2'b11;
    always @(posedge clk) begin
        rst_sync <= {rst_sync[0], btnC};
    end
    wire rst = rst_sync[1];

    // ---- chong rung nut bam & cong tac ----
    wire btnU_db, btnD_db, btnL_db, btnR_db;
    wire sw0_db, sw1_db, sw2_db, sw3_db;

    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_btnU (.clk(clk), .rst(rst), .sig_in(btnU),  .sig_out(btnU_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_btnD (.clk(clk), .rst(rst), .sig_in(btnD),  .sig_out(btnD_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_btnL (.clk(clk), .rst(rst), .sig_in(btnL),  .sig_out(btnL_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_btnR (.clk(clk), .rst(rst), .sig_in(btnR),  .sig_out(btnR_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_sw0  (.clk(clk), .rst(rst), .sig_in(sw[0]), .sig_out(sw0_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_sw1  (.clk(clk), .rst(rst), .sig_in(sw[1]), .sig_out(sw1_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_sw2  (.clk(clk), .rst(rst), .sig_in(sw[2]), .sig_out(sw2_db));
    debounce #(.COUNT_MAX(DEBOUNCE_MAX)) u_db_sw3  (.clk(clk), .rst(rst), .sig_in(sw[3]), .sig_out(sw3_db));

    assign mic_lr = sw0_db;
    assign amp_sd = ~rst;

    // ---- I2S master dung chung cho INMP441 va MAX98357A ----
    wire               i2s_sck, i2s_ws, i2s_dout;
    wire signed [23:0] left_data, right_data;
    wire               left_valid, right_valid;
    wire [23:0]        play_sample;
    wire               play_valid;
    wire               tx_req;

    i2s_master #(
        .CLK_DIV_HALF(16)
    ) u_i2s (
        .clk        (clk),
        .rst        (rst),
        .i2s_sck    (i2s_sck),
        .i2s_ws     (i2s_ws),
        .i2s_sd     (mic_sd),
        .i2s_dout   (i2s_dout),
        .left_data  (left_data),
        .left_valid (left_valid),
        .right_data (right_data),
        .right_valid(right_valid),
        .tx_left    (play_sample),
        .tx_right   (play_sample),
        .tx_req     (tx_req)
    );

    assign mic_sck  = i2s_sck;
    assign mic_ws   = i2s_ws;
    assign amp_bclk = i2s_sck;
    assign amp_lrc  = i2s_ws;
    assign amp_din  = i2s_dout;

    // ---- huong XUONG: UART -> audio FIFO + LCD + trang thai ----
    wire        credit;
    wire        fifo_empty;
    wire        play_overflow;
    wire        lcd_wr_en;
    wire [4:0]  lcd_wr_addr;
    wire [7:0]  lcd_wr_data;
    wire        lcd_commit;
    wire [2:0]  host_state;
    wire        host_vad_active;
    wire        host_dir_en2vi;
    wire [6:0]  lat_sec;
    wire [6:0]  lat_csec;
    wire        lat_valid;

    audio_player #(
        .CLKS_PER_BIT(CLKS_PER_BIT),
        .ADDR_W      (13),
        .CREDIT_SHIFT(8)
    ) u_player (
        .clk            (clk),
        .rst            (rst),
        .enable         (1'b1),
        .uart_rxd       (RsRx),
        .credit         (credit),
        .play_req       (tx_req),
        .play_sample    (play_sample),
        .play_valid     (play_valid),
        .fifo_empty     (fifo_empty),
        .overflow       (play_overflow),
        .lcd_wr_en      (lcd_wr_en),
        .lcd_wr_addr    (lcd_wr_addr),
        .lcd_wr_data    (lcd_wr_data),
        .lcd_commit     (lcd_commit),
        .host_state     (host_state),
        .host_vad_active(host_vad_active),
        .host_dir_en2vi (host_dir_en2vi),
        .lat_sec        (lat_sec),
        .lat_csec       (lat_csec),
        .lat_valid      (lat_valid)
    );

    // ---- LCD1602 I2C (open-drain tren Pmod JB) ----
    wire lcd_scl_oe, lcd_sda_oe;
    wire lcd_ok, lcd_addr_3f;

    assign lcd_scl = lcd_scl_oe ? 1'b0 : 1'bz;
    assign lcd_sda = lcd_sda_oe ? 1'b0 : 1'bz;

    lcd1602_i2c #(
        .QUARTER_CLKS   (I2C_QUARTER),
        .POWERUP_CLKS   (LCD_POWERUP),
        .WAIT_5MS_CLKS  (LCD_WAIT_5MS),
        .WAIT_3MS_CLKS  (LCD_WAIT_3MS),
        .WAIT_1MS_CLKS  (LCD_WAIT_1MS),
        .WAIT_100US_CLKS(LCD_WAIT_100US),
        .RETRY_CLKS     (LCD_RETRY)
    ) u_lcd (
        .clk        (clk),
        .rst        (rst),
        .wr_en      (lcd_wr_en),
        .wr_addr    (lcd_wr_addr),
        .wr_data    (lcd_wr_data),
        .commit     (lcd_commit),
        .lcd_ok     (lcd_ok),
        .lcd_addr_3f(lcd_addr_3f),
        .scl_oe     (lcd_scl_oe),
        .sda_oe     (lcd_sda_oe),
        .sda_in     (lcd_sda)
    );

    // ---- huong LEN: mic + credit + telemetry -> UART ----
    wire signed [23:0] mic_sample = sw0_db ? right_data  : left_data;
    wire               mic_valid  = sw0_db ? right_valid : left_valid;
    wire               mic_overflow;

    wire [5:0] btn_sw_state = {sw2_db, sw1_db, btnR_db, btnL_db, btnD_db, btnU_db};
    wire [3:0] hw_status    = {mic_overflow, sw3_db, lcd_addr_3f, lcd_ok};

    audio_uart_streamer #(
        .CLKS_PER_BIT(CLKS_PER_BIT),
        .HB0_CLKS    (HB0_CLKS),
        .HB1_CLKS    (HB1_CLKS)
    ) u_stream (
        .clk         (clk),
        .rst         (rst),
        .sample      (mic_sample),
        .sample_valid(mic_valid),
        .credit_req  (credit),
        .btn_sw_state(btn_sw_state),
        .hw_status   (hw_status),
        .uart_txd    (RsTx),
        .overflow    (mic_overflow)
    );

    // ---- LED 7 doan ----
    seven_seg_ctrl u_seg (
        .clk       (clk),
        .rst       (rst),
        .host_state(host_state),
        .lat_valid (lat_valid),
        .lat_sec   (lat_sec),
        .lat_csec  (lat_csec),
        .lcd_ok    (lcd_ok),
        .seg       (seg),
        .dp        (dp),
        .an        (an)
    );

    // ---- LED thanh ----
    vu_meter #(.N_LED(7), .FIRST_BIT(8), .STEP(2)) u_vu_mic (
        .clk(clk), .rst(rst),
        .sample(mic_sample), .valid(mic_valid),
        .bar(led[6:0])
    );

    vu_meter #(.N_LED(7), .FIRST_BIT(8), .STEP(2)) u_vu_play (
        .clk(clk), .rst(rst),
        .sample(play_sample), .valid(play_valid),
        .bar(led[14:8])
    );

    assign led[7]  = (host_state == 3'd1) | btnU_db;
    assign led[15] = lcd_ok;

endmodule
