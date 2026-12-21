// ============================================================================
// seven_seg_ctrl.v
// Quet 4 LED 7 doan tren Basys 3 (active-low an[3:0], seg[6:0], dp) ~763 Hz:
//   - state 1 (Listening)   : "rEC " (dp0 nhap nhay)
//   - state 2 (Translating) : "trAn" (dp0 nhap nhay)
//   - state 3 (Playing)     : "PLAy"
//   - state 4 (Error)       : "Err "
//   - state 0 (Idle):
//       + lat_valid == 1: do tre (sec < 10 -> "S.CC", sec >= 10 -> "SS.C")
//       + lat_valid == 0: "rEdy" (dp0 sang khi lcd_ok == 1)
// ============================================================================
module seven_seg_ctrl (
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] host_state,
    input  wire       lat_valid,
    input  wire [6:0] lat_sec,
    input  wire [6:0] lat_csec,
    input  wire       lcd_ok,
    output reg  [6:0] seg,
    output reg        dp,
    output reg  [3:0] an
);

    // Character codes
    localparam [4:0] C_BLANK = 5'd10,
                     C_r     = 5'd11,
                     C_E     = 5'd12,
                     C_C     = 5'd13,
                     C_t     = 5'd14,
                     C_A     = 5'd15,
                     C_n     = 5'd16,
                     C_P     = 5'd17,
                     C_L     = 5'd18,
                     C_y     = 5'd19,
                     C_d     = 5'd20;

    // Bin (0..99) -> tens/ones (khong dung phep chia)
    function [7:0] to_bcd(input [6:0] val);
        reg [6:0] v;
        reg [3:0] t;
        begin
            v = (val > 7'd99) ? 7'd99 : val;
            t = 4'd0;
            if (v >= 7'd80) begin v = v - 7'd80; t = t + 4'd8; end
            if (v >= 7'd40) begin v = v - 7'd40; t = t + 4'd4; end
            if (v >= 7'd20) begin v = v - 7'd20; t = t + 4'd2; end
            if (v >= 7'd10) begin v = v - 7'd10; t = t + 4'd1; end
            to_bcd = {t, v[3:0]};
        end
    endfunction

    // Giai ma ky tu sang seg[6:0] = {g, f, e, d, c, b, a} (active-low)
    function [6:0] glyph(input [4:0] code);
        case (code)
            5'd0:    glyph = 7'b100_0000;
            5'd1:    glyph = 7'b111_1001;
            5'd2:    glyph = 7'b010_0100;
            5'd3:    glyph = 7'b011_0000;
            5'd4:    glyph = 7'b001_1001;
            5'd5:    glyph = 7'b001_0010;
            5'd6:    glyph = 7'b000_0010;
            5'd7:    glyph = 7'b111_1000;
            5'd8:    glyph = 7'b000_0000;
            5'd9:    glyph = 7'b001_0000;
            C_r:     glyph = 7'b010_1111; // r
            C_E:     glyph = 7'b000_0110; // E
            C_C:     glyph = 7'b100_0110; // C
            C_t:     glyph = 7'b000_0111; // t
            C_A:     glyph = 7'b000_1000; // A
            C_n:     glyph = 7'b010_1011; // n
            C_P:     glyph = 7'b000_1100; // P
            C_L:     glyph = 7'b100_0111; // L
            C_y:     glyph = 7'b001_0001; // y
            C_d:     glyph = 7'b010_0001; // d
            default: glyph = 7'b111_1111; // blank
        endcase
    endfunction

    reg [25:0] scan_cnt;
    always @(posedge clk) begin
        if (rst) scan_cnt <= 26'd0;
        else     scan_cnt <= scan_cnt + 26'd1;
    end

    wire [1:0] dig_sel = scan_cnt[17:16];
    wire       blink   = scan_cnt[24];   // ~3 Hz

    wire [7:0] sec_bcd  = to_bcd(lat_sec);
    wire [7:0] csec_bcd = to_bcd(lat_csec);

    reg [4:0] d3, d2, d1, d0;
    reg [3:0] dp_mask; // 1 = sang

    always @(*) begin
        d3 = C_BLANK; d2 = C_BLANK; d1 = C_BLANK; d0 = C_BLANK;
        dp_mask = 4'b0000;
        case (host_state)
            3'd1: begin // rEC
                d3 = C_r; d2 = C_E; d1 = C_C; d0 = C_BLANK;
                dp_mask = {3'b000, blink};
            end
            3'd2: begin // trAn
                d3 = C_t; d2 = C_r; d1 = C_A; d0 = C_n;
                dp_mask = {3'b000, blink};
            end
            3'd3: begin // PLAy
                d3 = C_P; d2 = C_L; d1 = C_A; d0 = C_y;
            end
            3'd4: begin // Err
                d3 = C_E; d2 = C_r; d1 = C_r; d0 = C_BLANK;
            end
            default: begin // Idle
                if (lat_valid) begin
                    if (lat_sec < 7'd10) begin
                        // S.CC (vd: 1.42)
                        d3 = C_BLANK;
                        d2 = {1'b0, sec_bcd[3:0]};
                        d1 = {1'b0, csec_bcd[7:4]};
                        d0 = {1'b0, csec_bcd[3:0]};
                        dp_mask = 4'b0100;
                    end else begin
                        // SS.C (vd: 12.3)
                        d3 = C_BLANK;
                        d2 = {1'b0, sec_bcd[7:4]};
                        d1 = {1'b0, sec_bcd[3:0]};
                        d0 = {1'b0, csec_bcd[7:4]};
                        dp_mask = 4'b0010;
                    end
                end else begin
                    // rEdy
                    d3 = C_r; d2 = C_E; d1 = C_d; d0 = C_y;
                    dp_mask = {3'b000, lcd_ok};
                end
            end
        endcase
    end

    always @(*) begin
        case (dig_sel)
            2'd0: begin an = 4'b1110; seg = glyph(d0); dp = ~dp_mask[0]; end
            2'd1: begin an = 4'b1101; seg = glyph(d1); dp = ~dp_mask[1]; end
            2'd2: begin an = 4'b1011; seg = glyph(d2); dp = ~dp_mask[2]; end
            default: begin an = 4'b0111; seg = glyph(d3); dp = ~dp_mask[3]; end
        endcase
    end

endmodule
