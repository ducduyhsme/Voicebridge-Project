// ============================================================================
// audio_player.v
// Nhan mau am thanh va lenh dieu khien tu laptop qua UART, dem mau vao
// FIFO BRAM (8192 mau ~168 ms), xuat credit moi 2^CREDIT_SHIFT mau da phat,
// va chuyen tiep lenh LCD/trang thai/do tre ra ngoai.
// ============================================================================
module audio_player #(
    parameter CLKS_PER_BIT = 50,   // 100 MHz / 2 Mbaud
    parameter ADDR_W       = 13,   // FIFO 8192 mau (~168 ms)
    parameter CREDIT_SHIFT = 8     // 1 credit = 256 mau
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        enable,        // 1 = hoat dong; 0 = xoa FIFO, im lang

    input  wire        uart_rxd,      // <- RsRx
    output wire        credit,        // xung: vua phat xong 1 khoi 256 mau

    input  wire        play_req,      // xung tu i2s_master (tx_req)
    output reg  [23:0] play_sample,   // mau dua sang i2s_master
    output reg         play_valid,    // xung khi play_sample vua cap nhat
    output wire        fifo_empty,
    output reg         overflow,      // = 1 neu FIFO tung bi tran

    // ---- tin hieu dieu khien giai ma tu uart_rx_demux ----
    output wire        lcd_wr_en,
    output wire [4:0]  lcd_wr_addr,
    output wire [7:0]  lcd_wr_data,
    output wire        lcd_commit,
    output wire [2:0]  host_state,
    output wire        host_vad_active,
    output wire        host_dir_en2vi,
    output wire [6:0]  lat_sec,
    output wire [6:0]  lat_csec,
    output wire        lat_valid
);

    localparam DEPTH = 1 << ADDR_W;

    // ------------------------------------------------------------------
    // UART RX + demux am thanh / dieu khien
    // ------------------------------------------------------------------
    wire [7:0]  rx_data;
    wire        rx_valid;
    wire [23:0] wr_data;
    wire        wr_en;
    wire        flush;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk  (clk),
        .rst  (rst),
        .rxd  (uart_rxd),
        .data (rx_data),
        .valid(rx_valid)
    );

    uart_rx_demux u_demux (
        .clk            (clk),
        .rst            (rst),
        .rx_data        (rx_data),
        .rx_valid       (rx_valid),
        .audio_data     (wr_data),
        .audio_valid    (wr_en),
        .audio_flush    (flush),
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

    // ------------------------------------------------------------------
    // FIFO dong bo (Vivado suy ra Block RAM)
    // ------------------------------------------------------------------
    reg [23:0]       mem [0:DEPTH-1];
    reg [ADDR_W-1:0] wptr, rptr;
    reg [ADDR_W:0]   count;
    reg [23:0]       rd_q;
    reg              rd_pending;

    wire clear = rst | flush | ~enable;
    wire full  = (count == DEPTH);
    assign fifo_empty = (count == 0);

    wire do_wr = wr_en & ~full & enable;
    wire do_rd = play_req & ~fifo_empty & enable;

    always @(posedge clk) begin
        if (do_wr) mem[wptr] <= wr_data;
        rd_q <= mem[rptr];
    end

    always @(posedge clk) begin
        if (clear) begin
            wptr        <= 0;
            rptr        <= 0;
            count       <= 0;
            rd_pending  <= 1'b0;
            play_sample <= 24'd0;
            play_valid  <= 1'b0;
            if (rst) overflow <= 1'b0;
        end else begin
            play_valid <= 1'b0;
            if (wr_en & full & enable) overflow <= 1'b1;

            if (do_wr) wptr <= wptr + 1'b1;
            if (do_rd) rptr <= rptr + 1'b1;
            case ({do_wr, do_rd})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: ;
            endcase

            rd_pending <= do_rd;
            if (rd_pending) begin
                play_sample <= rd_q;
                play_valid  <= 1'b1;
            end else if (play_req & fifo_empty) begin
                play_sample <= 24'd0;          // het du lieu -> im lang
                play_valid  <= 1'b1;
            end
        end
    end

    // ------------------------------------------------------------------
    // Credit: cu 2^CREDIT_SHIFT mau da phat thi phat 1 xung
    // ------------------------------------------------------------------
    reg [CREDIT_SHIFT-1:0] rd_cnt;

    assign credit = do_rd & (&rd_cnt);

    always @(posedge clk) begin
        if (clear) rd_cnt <= 0;
        else if (do_rd) rd_cnt <= rd_cnt + 1'b1;
    end

endmodule
