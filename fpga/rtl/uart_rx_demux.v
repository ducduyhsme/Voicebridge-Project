// ============================================================================
// uart_rx_demux.v
// Tach luong byte UART tu laptop thanh am thanh va cac lenh dieu khien:
//   - Byte co bit[7]=1 LUON bat dau goi am thanh moi (tu dong bo tuc thi):
//       [1 s23..s17] [0 s16..s10] [0 s9..s3] -> audio_data (24 bit), audio_valid
//   - Khi dang o P_IDLE, cac byte dieu khien (bit[7]=0):
//       8'h7F              -> audio_flush (xung 1 clk)
//       8'h7E + 32 bytes   -> nap buffer LCD1602 (Row 0: 0..15, Row 1: 16..31)
//                             sau byte thu 31 phat xung lcd_commit
//       8'h7C + 1 byte     -> host_state[2:0], host_vad_active, host_dir_en2vi
//       8'h7B + 2 bytes    -> lat_sec[6:0], lat_csec[6:0], lat_valid
//                             (d0==0 && d1==0 -> lat_valid = 0)
// ============================================================================
module uart_rx_demux (
    input  wire        clk,
    input  wire        rst,
    input  wire [7:0]  rx_data,
    input  wire        rx_valid,

    // ---- am thanh ----
    output reg  [23:0] audio_data,
    output reg         audio_valid,
    output reg         audio_flush,

    // ---- LCD1602 staging buffer ----
    output reg         lcd_wr_en,
    output reg  [4:0]  lcd_wr_addr,
    output reg  [7:0]  lcd_wr_data,
    output reg         lcd_commit,

    // ---- trang thai & do tre cho LED 7 doan / LED bao ----
    output reg  [2:0]  host_state,
    output reg         host_vad_active,
    output reg         host_dir_en2vi,
    output reg  [6:0]  lat_sec,
    output reg  [6:0]  lat_csec,
    output reg         lat_valid
);

    localparam [7:0] CMD_FLUSH = 8'h7F,
                     CMD_LCD   = 8'h7E,
                     CMD_STAT  = 8'h7C,
                     CMD_LAT   = 8'h7B;

    localparam [2:0] P_IDLE = 3'd0,
                     P_AUD1 = 3'd1,
                     P_AUD2 = 3'd2,
                     P_LCD  = 3'd3,
                     P_STAT = 3'd4,
                     P_LAT0 = 3'd5,
                     P_LAT1 = 3'd6;

    reg [2:0] pst;
    reg [6:0] b0, b1;
    reg [4:0] lcd_idx;
    reg [6:0] lat_sec_tmp;

    wire [7:0] lcd_char = (rx_data < 8'h20 || rx_data > 8'h7D) ? 8'h20 : rx_data;

    always @(posedge clk) begin
        if (rst) begin
            pst             <= P_IDLE;
            b0              <= 7'd0;
            b1              <= 7'd0;
            lcd_idx         <= 5'd0;
            lat_sec_tmp     <= 7'd0;
            audio_data      <= 24'd0;
            audio_valid     <= 1'b0;
            audio_flush     <= 1'b0;
            lcd_wr_en       <= 1'b0;
            lcd_wr_addr     <= 5'd0;
            lcd_wr_data     <= 8'h20;
            lcd_commit      <= 1'b0;
            host_state      <= 3'd0;
            host_vad_active <= 1'b0;
            host_dir_en2vi  <= 1'b0;
            lat_sec         <= 7'd0;
            lat_csec        <= 7'd0;
            lat_valid       <= 1'b0;
        end else begin
            audio_valid <= 1'b0;
            audio_flush <= 1'b0;
            lcd_wr_en   <= 1'b0;
            lcd_commit  <= 1'b0;

            if (rx_valid) begin
                if (rx_data[7]) begin
                    // Tu dong bo tuc thi: byte bit7=1 luon la dau goi am thanh
                    b0  <= rx_data[6:0];
                    pst <= P_AUD1;
                end else begin
                    case (pst)
                        P_IDLE: begin
                            case (rx_data)
                                CMD_FLUSH: audio_flush <= 1'b1;
                                CMD_LCD: begin
                                    lcd_idx <= 5'd0;
                                    pst     <= P_LCD;
                                end
                                CMD_STAT: pst <= P_STAT;
                                CMD_LAT:  pst <= P_LAT0;
                                default:  pst <= P_IDLE;
                            endcase
                        end

                        P_AUD1: begin
                            b1  <= rx_data[6:0];
                            pst <= P_AUD2;
                        end

                        P_AUD2: begin
                            audio_data  <= {b0, b1, rx_data[6:0], 3'b000};
                            audio_valid <= 1'b1;
                            pst         <= P_IDLE;
                        end

                        P_LCD: begin
                            lcd_wr_en   <= 1'b1;
                            lcd_wr_addr <= lcd_idx;
                            lcd_wr_data <= lcd_char;
                            if (lcd_idx == 5'd31) begin
                                lcd_commit <= 1'b1;
                                lcd_idx    <= 5'd0;
                                pst        <= P_IDLE;
                            end else begin
                                lcd_idx <= lcd_idx + 5'd1;
                            end
                        end

                        P_STAT: begin
                            host_state      <= rx_data[2:0];
                            host_vad_active <= rx_data[3];
                            host_dir_en2vi  <= rx_data[4];
                            pst             <= P_IDLE;
                        end

                        P_LAT0: begin
                            lat_sec_tmp <= rx_data[6:0];
                            pst         <= P_LAT1;
                        end

                        P_LAT1: begin
                            if (lat_sec_tmp == 7'd0 && rx_data[6:0] == 7'd0) begin
                                lat_sec   <= 7'd0;
                                lat_csec  <= 7'd0;
                                lat_valid <= 1'b0;
                            end else begin
                                lat_sec   <= lat_sec_tmp;
                                lat_csec  <= rx_data[6:0];
                                lat_valid <= 1'b1;
                            end
                            pst <= P_IDLE;
                        end

                        default: pst <= P_IDLE;
                    endcase
                end
            end
        end
    end

endmodule
