// ============================================================================
// i2c_master.v
// Bo dieu khien I2C Master open-drain toc do chuan 100 kHz (QUARTER_CLKS=250
// voi clock 100 MHz). Ho tro:
//   - recover: phat 9 xung SCL voi SDA tha noi + dieu kien STOP de giai thoat
//              slave PCF8574 neu bi ket sau khi FPGA reset.
//   - start  : ghi 1 byte toi dia chi 7 bit: START -> {addr,0} -> ACK ->
//              data -> ACK -> STOP. Xuat 'done' (1 clk) va 'ack_err'.
//
// Quy uoc open-drain: scl_oe=1 -> keo SCL xuong 0; scl_oe=0 -> tha noi (Hi-Z).
// SDA chi thay doi khi SCL dang muc thap, tru dieu kien START va STOP.
// ============================================================================
module i2c_master #(
    parameter QUARTER_CLKS = 250
)(
    input  wire       clk,
    input  wire       rst,

    input  wire       start,
    input  wire       recover,
    input  wire [6:0] addr,
    input  wire [7:0] data,

    output reg        busy,
    output reg        done,
    output reg        ack_err,

    output reg        scl_oe,
    output reg        sda_oe,
    input  wire       sda_in
);

    localparam QW = (QUARTER_CLKS > 1) ? $clog2(QUARTER_CLKS) : 1;

    localparam [3:0] S_IDLE      = 4'd0,
                     S_REC_CLK   = 4'd1,
                     S_START     = 4'd2,
                     S_SEND_BIT  = 4'd3,
                     S_GET_ACK   = 4'd4,
                     S_STOP      = 4'd5;

    reg [3:0]    state;
    reg [QW-1:0] qcnt;
    reg [1:0]    phase;
    reg [1:0]    sda_sync;
    reg [7:0]    shreg;
    reg [7:0]    data_lat;
    reg [2:0]    bit_idx;
    reg [3:0]    rec_cnt;
    reg          byte_phase;   // 0 = addr+W, 1 = data

    wire qtick = (qcnt == QUARTER_CLKS - 1);
    wire sda_s = sda_sync[1];

    always @(posedge clk) begin
        if (rst) begin
            state      <= S_IDLE;
            qcnt       <= 0;
            phase      <= 2'd0;
            sda_sync   <= 2'b11;
            shreg      <= 8'd0;
            data_lat   <= 8'd0;
            bit_idx    <= 3'd0;
            rec_cnt    <= 4'd0;
            byte_phase <= 1'b0;
            busy       <= 1'b0;
            done       <= 1'b0;
            ack_err    <= 1'b0;
            scl_oe     <= 1'b0;
            sda_oe     <= 1'b0;
        end else begin
            sda_sync <= {sda_sync[0], sda_in};
            done     <= 1'b0;

            if (state == S_IDLE) begin
                scl_oe <= 1'b0;
                sda_oe <= 1'b0;
                qcnt   <= 0;
                phase  <= 2'd0;
                if (recover) begin
                    busy    <= 1'b1;
                    ack_err <= 1'b0;
                    rec_cnt <= 4'd0;
                    state   <= S_REC_CLK;
                end else if (start) begin
                    busy       <= 1'b1;
                    ack_err    <= 1'b0;
                    shreg      <= {addr, 1'b0};
                    data_lat   <= data;
                    byte_phase <= 1'b0;
                    bit_idx    <= 3'd7;
                    state      <= S_START;
                end else begin
                    busy <= 1'b0;
                end
            end else if (qtick) begin
                qcnt <= 0;
                case (state)
                    // 9 xung SCL voi SDA tha noi de giai thoat slave bi ket
                    S_REC_CLK: begin
                        sda_oe <= 1'b0;
                        case (phase)
                            2'd0: begin scl_oe <= 1'b1; phase <= 2'd1; end
                            2'd1: begin scl_oe <= 1'b1; phase <= 2'd2; end
                            2'd2: begin scl_oe <= 1'b0; phase <= 2'd3; end
                            default: begin
                                scl_oe <= 1'b0;
                                phase  <= 2'd0;
                                if (rec_cnt == 4'd8) begin
                                    state <= S_STOP;
                                end else begin
                                    rec_cnt <= rec_cnt + 4'd1;
                                end
                            end
                        endcase
                    end

                    // START: SDA keo xuong khi SCL dang cao, roi keo SCL xuong
                    S_START: begin
                        case (phase)
                            2'd0: begin sda_oe <= 1'b0; scl_oe <= 1'b0; phase <= 2'd1; end
                            2'd1: begin sda_oe <= 1'b1; scl_oe <= 1'b0; phase <= 2'd2; end
                            2'd2: begin sda_oe <= 1'b1; scl_oe <= 1'b0; phase <= 2'd3; end
                            default: begin
                                sda_oe <= 1'b1;
                                scl_oe <= 1'b1;
                                phase  <= 2'd0;
                                state  <= S_SEND_BIT;
                            end
                        endcase
                    end

                    // Truyen 1 bit MSB-first (data doi khi SCL thap)
                    S_SEND_BIT: begin
                        case (phase)
                            2'd0: begin
                                scl_oe <= 1'b1;
                                sda_oe <= ~shreg[bit_idx];
                                phase  <= 2'd1;
                            end
                            2'd1: begin
                                scl_oe <= 1'b0;   // SCL len cao
                                phase  <= 2'd2;
                            end
                            2'd2: begin
                                scl_oe <= 1'b0;   // giu SCL cao
                                phase  <= 2'd3;
                            end
                            default: begin
                                scl_oe <= 1'b1;   // keo SCL xuong
                                phase  <= 2'd0;
                                if (bit_idx == 3'd0) begin
                                    state <= S_GET_ACK;
                                end else begin
                                    bit_idx <= bit_idx - 3'd1;
                                end
                            end
                        endcase
                    end

                    // Doc bit ACK (slave keo SDA xuong 0 la ACK)
                    S_GET_ACK: begin
                        case (phase)
                            2'd0: begin
                                scl_oe <= 1'b1;
                                sda_oe <= 1'b0;   // tha noi SDA cho slave
                                phase  <= 2'd1;
                            end
                            2'd1: begin
                                scl_oe <= 1'b0;   // SCL len cao
                                phase  <= 2'd2;
                            end
                            2'd2: begin
                                if (sda_s) ack_err <= 1'b1;
                                scl_oe <= 1'b0;
                                phase  <= 2'd3;
                            end
                            default: begin
                                scl_oe <= 1'b1;
                                phase  <= 2'd0;
                                if (ack_err) begin
                                    state <= S_STOP;
                                end else if (!byte_phase) begin
                                    byte_phase <= 1'b1;
                                    shreg      <= data_lat;
                                    bit_idx    <= 3'd7;
                                    state      <= S_SEND_BIT;
                                end else begin
                                    state <= S_STOP;
                                end
                            end
                        endcase
                    end

                    // STOP: SDA tang tu 0 len 1 khi SCL dang cao
                    S_STOP: begin
                        case (phase)
                            2'd0: begin sda_oe <= 1'b1; scl_oe <= 1'b1; phase <= 2'd1; end
                            2'd1: begin sda_oe <= 1'b1; scl_oe <= 1'b0; phase <= 2'd2; end
                            2'd2: begin sda_oe <= 1'b0; scl_oe <= 1'b0; phase <= 2'd3; end
                            default: begin
                                sda_oe <= 1'b0;
                                scl_oe <= 1'b0;
                                phase  <= 2'd0;
                                busy   <= 1'b0;
                                done   <= 1'b1;
                                state  <= S_IDLE;
                            end
                        endcase
                    end

                    default: state <= S_IDLE;
                endcase
            end else begin
                qcnt <= qcnt + 1'b1;
            end
        end
    end

endmodule
