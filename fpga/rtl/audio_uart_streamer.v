// ============================================================================
// audio_uart_streamer.v
// Gui mau mic len laptop qua UART 2 Mbaud, xen ke cac byte dieu khien GIUA
// cac goi mau mic (gioi han toi da 1 byte dieu khien / 1 khung 2048 clk):
//   - Goi mau mic (3 byte): [1 s23..s17] [0 s16..s10] [0 s9..s3]   (1500 clk)
//   - Uu tien 1: 0x4B ('K') - credit phat audio                    ( 500 clk)
//   - Uu tien 2: {2'b00, btn_sw_state[5:0]} (0x00..0x3F)           ( 500 clk)
//   - Uu tien 3: {4'b0110, hw_status[3:0]}  (0x60..0x6F)           ( 500 clk)
// Tong toi da = 1500 + 500 = 2000 clk < 2048 clk -> khong bao gio tran mic.
// ============================================================================
module audio_uart_streamer #(
    parameter CLKS_PER_BIT = 50,
    parameter HB0_CLKS     = 10_000_000,   // ~100 ms heartbeat cho btn_sw_state
    parameter HB1_CLKS     = 50_000_000    // ~500 ms heartbeat cho hw_status
)(
    input  wire        clk,
    input  wire        rst,
    input  wire [23:0] sample,             // mau mic 24 bit bu 2
    input  wire        sample_valid,       // xung 1 chu ky khi co mau moi
    input  wire        credit_req,         // xung: can gui 1 byte credit
    input  wire [5:0]  btn_sw_state,       // {sw2, sw1, btnR, btnL, btnD, btnU}
    input  wire [3:0]  hw_status,          // {mic_overflow, sw3, lcd_addr_3f, lcd_ok}
    output wire        uart_txd,           // -> RsTx
    output reg         overflow            // = 1 (giu) neu tung mat mau mic
);

    localparam [7:0] CREDIT_BYTE = 8'h4B;
    localparam HB0_W = (HB0_CLKS > 1) ? $clog2(HB0_CLKS) : 1;
    localparam HB1_W = (HB1_CLKS > 1) ? $clog2(HB1_CLKS) : 1;

    reg  [23:0] hold;
    reg  [1:0]  idx;
    reg         sending;
    reg         tx_start;
    reg  [7:0]  tx_byte;
    reg  [7:0]  credit_pending;
    reg         ctrl_sent_this_frame;

    reg  [5:0]       prev_btn_sw;
    reg  [3:0]       prev_hw_stat;
    reg              telem0_pending;
    reg              telem1_pending;
    reg  [HB0_W-1:0] hb0_cnt;
    reg  [HB1_W-1:0] hb1_cnt;

    wire tx_busy;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk  (clk),
        .rst  (rst),
        .data (tx_byte),
        .start(tx_start),
        .tx   (uart_txd),
        .busy (tx_busy)
    );

    wire can_issue   = ~tx_busy & ~tx_start;
    wire send_sample = can_issue &  sending;
    wire can_ctrl    = can_issue & ~sending & ~sample_valid & ~ctrl_sent_this_frame;
    wire send_credit = can_ctrl & (credit_pending != 8'd0);
    wire send_telem0 = can_ctrl & (credit_pending == 8'd0) & telem0_pending;
    wire send_telem1 = can_ctrl & (credit_pending == 8'd0) & ~telem0_pending & telem1_pending;

    wire hb0_tick = (hb0_cnt == HB0_CLKS - 1);
    wire hb1_tick = (hb1_cnt == HB1_CLKS - 1);

    always @(posedge clk) begin
        if (rst) begin
            hold                 <= 24'd0;
            idx                  <= 2'd0;
            sending              <= 1'b0;
            tx_start             <= 1'b0;
            tx_byte              <= 8'hFF;
            overflow             <= 1'b0;
            credit_pending       <= 8'd0;
            ctrl_sent_this_frame <= 1'b0;
            prev_btn_sw          <= 6'd0;
            prev_hw_stat         <= 4'd0;
            telem0_pending       <= 1'b1;   // gui ngay trang thai ban dau sau reset
            telem1_pending       <= 1'b1;
            hb0_cnt              <= 0;
            hb1_cnt              <= 0;
        end else begin
            tx_start <= 1'b0;

            // heartbeat timers
            if (hb0_tick) hb0_cnt <= 0;
            else          hb0_cnt <= hb0_cnt + 1'b1;

            if (hb1_tick) hb1_cnt <= 0;
            else          hb1_cnt <= hb1_cnt + 1'b1;

            // nhan mau mic moi -> mo lai slot gui 1 byte dieu khien cho khung moi
            if (sample_valid) begin
                ctrl_sent_this_frame <= 1'b0;
                if (sending)
                    overflow <= 1'b1;
                else begin
                    hold    <= sample;
                    idx     <= 2'd0;
                    sending <= 1'b1;
                end
            end

            // phat 3 byte cua goi mau mic (uu tien cao nhat)
            if (send_sample) begin
                case (idx)
                    2'd0:    tx_byte <= {1'b1, hold[23:17]};
                    2'd1:    tx_byte <= {1'b0, hold[16:10]};
                    default: tx_byte <= {1'b0, hold[9:3]};
                endcase
                tx_start <= 1'b1;
                if (idx == 2'd2) sending <= 1'b0;
                else             idx     <= idx + 2'd1;
            end
            // uu tien 1: byte credit
            else if (send_credit) begin
                tx_byte              <= CREDIT_BYTE;
                tx_start             <= 1'b1;
                ctrl_sent_this_frame <= 1'b1;
            end
            // uu tien 2: telemetry nut bam & cong tac (0x00..0x3F)
            else if (send_telem0) begin
                tx_byte              <= {2'b00, btn_sw_state};
                tx_start             <= 1'b1;
                ctrl_sent_this_frame <= 1'b1;
                prev_btn_sw          <= btn_sw_state;
            end
            // uu tien 3: telemetry trang thai phan cung (0x60..0x6F)
            else if (send_telem1) begin
                tx_byte              <= {4'b0110, hw_status};
                tx_start             <= 1'b1;
                ctrl_sent_this_frame <= 1'b1;
                prev_hw_stat         <= hw_status;
            end

            // dem credit
            case ({credit_req, send_credit})
                2'b10: credit_pending <= credit_pending + 8'd1;
                2'b01: credit_pending <= credit_pending - 8'd1;
                default: ;
            endcase

            // chot yeu cau gui telemetry khi thay doi hoac den nhip heartbeat
            if ((btn_sw_state != prev_btn_sw) || hb0_tick)
                telem0_pending <= 1'b1;
            else if (send_telem0)
                telem0_pending <= 1'b0;

            if ((hw_status != prev_hw_stat) || hb1_tick)
                telem1_pending <= 1'b1;
            else if (send_telem1)
                telem1_pending <= 1'b0;
        end
    end

endmodule
