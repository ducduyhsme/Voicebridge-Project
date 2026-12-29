# Nhánh A · Bài 04: `seven_seg_ctrl.v` — Điều khiển 4 LED 7 đoạn Active-Low

> **File mã nguồn:** [fpga/rtl/seven_seg_ctrl.v](../../fpga/rtl/seven_seg_ctrl.v) (148 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 01` ──▶ `Bài 02` ──▶ `Bài 03` ──▶ **`Bài 04 (seven_seg_ctrl.v)`** ──▶ `Bài 12 (voicebridge_top.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01–03)
- **Active-Low (Bài 01):** `0` là BẬT đèn, `1` là TẮT đèn (ngược với `LED0..15` ở Bài 03!).
- **Mạch tổ hợp `always @(*)` dùng `=` vs mạch tuần tự `always @(posedge clk)` dùng `<=`** (Bài 01).
- **Bộ đếm chia thời gian bằng bit cao của counter** (mở rộng từ `cnt` ở Bài 02).

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Kỹ thuật quét thời gian (Time-Division Multiplexing)** trên 4 LED 7 đoạn dùng chung 7 chân `seg[6:0]`.
2. **`function ... endfunction`** trong Verilog để tái sử dụng mạch tổ hợp sạch sẽ (`to_bcd` và `glyph`).
3. **Đổi số nhị phân `0..99` sang chữ số hàng chục/đơn vị (BCD) KHÔNG DÙNG PHÉP CHIA `/ 10`** (tiết kiệm cực nhiều tài nguyên FPGA!).
4. **Quy tắc chống Latch trong `always @(*)`:** luôn gán giá trị mặc định đầu khối và luôn có nhánh `default:` trong `case`.

---

## 3. Vì sao 4 chữ số trên Basys 3 chỉ cần 12 chân thay vì 32 chân?

Mỗi số LED 7 đoạn có 7 thanh (`a, b, c, d, e, f, g`) + 1 dấu chấm `dp` = 8 đèn LED. Nếu nối riêng 4 số sẽ tốn `4 × 8 = 32` chân FPGA.
Trên Basys 3, nhà sản xuất nối **song song toàn bộ chân `seg[6:0]` và `dp` của cả 4 số vào chung 1 bus 8 dây**, còn mỗi số có 1 chân công tắc chung **`an[3:0]` (Anode — tích cực mức thấp `0`)**:
- Kéo `an = 4'b1110` (chỉ `an[0] = 0`) → chỉ bật số ngoài cùng bên phải (chữ số 0).
- Kéo `an = 4'b1101` (chỉ `an[1] = 0`) → chỉ bật số thứ 1.
- Kéo `an = 4'b1011` → bật số thứ 2; `4'b0111` → bật số thứ 3 (ngoài cùng bên trái).

Bằng cách luân phiên bật từng số ở tần số **~763 Hz** (mỗi số sáng ~190 lần/giây), hiện tượng lưu ảnh trên võng mạc làm mắt người thấy **cả 4 chữ số sáng cùng lúc, không hề nhấp nháy**!

---

## 4. Mổ xẻ từng đoạn code trong `fpga/rtl/seven_seg_ctrl.v`

### Phần 1: Cổng giao tiếp & Bảng mã ký tự (Dòng 12–36)
```verilog
module seven_seg_ctrl (
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] host_state,   // 0=Idle, 1=rEC, 2=trAn, 3=PLAy, 4=Err
    input  wire       lat_valid,    // 1 = da co do tre do duoc tu Python
    input  wire [6:0] lat_sec,      // Phan giay (0..99)
    input  wire [6:0] lat_csec,     // Phan tram giay (0..99)
    input  wire       lcd_ok,       // 1 = LCD1602 I2C hoat dong tot
    output reg  [6:0] seg,          // {g, f, e, d, c, b, a} active-low
    output reg        dp,           // Dau cham thap phan, active-low
    output reg  [3:0] an            // Chon 1 trong 4 chu so, active-low
);
```
- `C_BLANK = 5'd10` đến `C_d = 5'd20` (`Dòng 25–36`): Các số `0..9` dùng mã `5'd0..5'd9`, còn các chữ cái hiển thị trạng thái (`r, E, C, t, A, n, P, L, y, d`) dùng mã `11..20`. Tổng cộng cần 5 bit (`0..31`).

### Phần 2: Hàm `to_bcd` — Tách hàng chục & hàng đơn vị KHÔNG CẦN PHÉP CHIA (Dòng 38–50)
```verilog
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
```
**Tại sao lại trừ 80, 40, 20, 10 mà không viết `val / 10` và `val % 10`?**
- Trong phần cứng FPGA, phép chia `/` tốn rất nhiều LUT và đường trễ dài (dễ vi phạm timing 100 MHz).
- Mọi chữ số hàng chục `t` từ `0..9` đều phân tích được thành tổng của **4 trọng số nhị phân** `8, 4, 2, 1` (tương ứng `80, 40, 20, 10`)!
- **Chạy thử với `val = 73` (`0.73` giây):**
  - `73 >= 80`? Sai (`t = 0, v = 73`).
  - `73 >= 40`? Đúng → `v = 33`, `t = 4`.
  - `33 >= 20`? Đúng → `v = 13`, `t = 4 + 2 = 6`.
  - `13 >= 10`? Đúng → `v = 3`, `t = 6 + 1 = 7`.
  - Kết quả ghép `{t, v[3:0]}` = `{4'd7, 4'd3}` → **hàng chục = `7`, hàng đơn vị = `3`**! Chỉ tốn đúng 4 phép trừ siêu nhỏ!

### Phần 3: Hàm `glyph` — Bảng tra (Lookup Table) vẽ nét LED 7 đoạn (Dòng 52–77)
```verilog
    // Giai ma ky tu sang seg[6:0] = {g, f, e, d, c, b, a} (active-low)
    function [6:0] glyph(input [4:0] code);
        case (code)
            5'd0:    glyph = 7'b100_0000;   // g=1 (tat), f,e,d,c,b,a=0 (sang) -> so 0!
            5'd1:    glyph = 7'b111_1001;   // chi b,c=0 (sang) -> so 1!
            ...
            C_r:     glyph = 7'b010_1111;   // chi g,e=0 (sang) -> chu 'r'
            default: glyph = 7'b111_1111;   // tat het (blank)
        endcase
    endfunction
```
Sơ đồ 7 thanh LED trên Basys 3 (lưu ý `seg[0]=a`, `seg[1]=b`, ..., `seg[6]=g`):
```text
    --a--
   |     |
   f     b
   |     |
    --g--
   |     |
   e     c
   |     |
    --d--   .dp
```
Vì là **Active-Low**, bit `0` = sáng, bit `1` = tắt. Ví dụ chữ `P` (`7'b000_1100`): các thanh sáng là `g, f, e, b, a`, chỉ tắt `d, c` → tạo thành chữ `P` chuẩn!

### Phần 4: Bộ đếm 26-bit dùng chung cho cả quét LED lẫn nhấp nháy dấu chấm (Dòng 79–87)
```verilog
    reg [25:0] scan_cnt;
    always @(posedge clk) begin
        if (rst) scan_cnt <= 26'd0;
        else     scan_cnt <= scan_cnt + 26'd1;
    end

    wire [1:0] dig_sel = scan_cnt[17:16];
    wire       blink   = scan_cnt[24];   // ~3 Hz
```
Một bộ đếm 26-bit chạy tự do ở 100 MHz sinh ra **2 tần số khác nhau miễn phí** chỉ bằng cách trích bit:
- `scan_cnt[17:16]` đổi giá trị mỗi $2^{16} = 65\,536$ chu kỳ clock:
  - Tần số đổi chữ số = $\frac{100\,000\,000}{65\,536} \approx 1526\text{ Hz}$ → mỗi chữ số sáng lại $\frac{1526}{4} \approx \mathbf{381\text{ Hz}}$ (siêu mịn, quay camera điện thoại cũng không giật!).
- `scan_cnt[24]` đảo mức mỗi $2^{24} = 16\,777\,216$ chu kỳ → chu kỳ nháy toàn phần $\approx \frac{2^{25}}{10^8} \approx 0.335\text{ s}$ (**~3 Hz**), dùng để nhấp nháy dấu chấm `dp` khi đang thu âm (`rEC.`) hoặc đang dịch (`trAn.`).

### Phần 5: Chọn nội dung 4 chữ số theo trạng thái (Dòng 92–135)
```verilog
    always @(*) begin
        d3 = C_BLANK; d2 = C_BLANK; d1 = C_BLANK; d0 = C_BLANK;
        dp_mask = 4'b0000;
        case (host_state)
            3'd1: begin // rEC
                d3 = C_r; d2 = C_E; d1 = C_C; d0 = C_BLANK;
                dp_mask = {3'b000, blink};
            end
            ...
```
- **Tại sao dòng 93–94 lại gán sẵn `C_BLANK` và `dp_mask = 4'b0000` ở ĐẦU khối `always @(*)`?**
  - Trong Verilog, nếu có một nhánh `if`/`case` nào đó quên gán giá trị cho `d0` hoặc `dp_mask`, Vivado sẽ buộc phải đẻ ra **Latch** (phần tử nhớ không có clock, cực kỳ nguy hiểm trong FPGA!). Việc gán giá trị mặc định ngay đầu `always @(*)` đảm bảo **100% không bao giờ sinh Latch**.
- Khi `host_state == 0` (Idle):
  - Nếu `lat_valid == 1` và `lat_sec < 10` (ví dụ `1.42` giây): hiển thị ` 1.42` với `dp_mask = 4'b0100` (bật dấu chấm ở chữ số `d2`).
  - Nếu `lat_sec >= 10` (ví dụ `12.3` giây): tự dịch sang format ` 12.3` với `dp_mask = 4'b0010`!
  - Nếu mới bật máy (`lat_valid == 0`): hiển thị `rEdy` và dấu chấm ngoài cùng bên phải sáng khi `lcd_ok == 1` — chỉ nhìn LED 7 đoạn đã biết LCD nhận I2C chưa!

### Phần 6: Bộ chọn kênh ra chân vật lý (Dòng 137–144)
```verilog
    always @(*) begin
        case (dig_sel)
            2'd0:    begin an = 4'b1110; seg = glyph(d0); dp = ~dp_mask[0]; end
            2'd1:    begin an = 4'b1101; seg = glyph(d1); dp = ~dp_mask[1]; end
            2'd2:    begin an = 4'b1011; seg = glyph(d2); dp = ~dp_mask[2]; end
            default: begin an = 4'b0111; seg = glyph(d3); dp = ~dp_mask[3]; end
        endcase
    end
```
- Để ý `dp = ~dp_mask[0]`: Trong nội bộ ta quy ước `dp_mask = 1` là sáng cho dễ suy nghĩ, rồi chỉ đảo `~` duy nhất ở ngõ ra để khớp Active-Low của Basys 3!

---

## 5. Tự kiểm tra & Câu hỏi giám khảo
1. **Tại sao trong `seven_seg_ctrl.v`, `an` và `seg` được khai báo là `output reg` dù chúng không hề nằm trong `always @(posedge clk)`?**
   > *Trả lời:* Đó là quy tắc cú pháp của Verilog-2001: mọi tín hiệu được gán bên trái bên trong khối `always` (dù là `always @(*)` tổ hợp) đều bắt buộc khai báo kiểu `reg`, nhưng Vivado tổng hợp nó thành mạch tổ hợp thuần (MUX/LUT), không phải Flip-Flop.
2. **Nếu độ trễ đo được là `0.73` giây (`lat_sec = 0`, `lat_csec = 73`, `lat_valid = 1`), 4 chữ số hiện gì và bit nào của `dp_mask` bằng `1`?**
   > *Trả lời:* Vì `lat_sec < 10`, nó hiện ` 0.73` (`d3=BLANK, d2=0, d1=7, d0=3`) và `dp_mask = 4'b0100` (dấu chấm sau số `0`).

---

## Điều hướng Cây Brainstorm
- [← Bài 03: `vu_meter.v`](03-vu-meter.md) | [↑ Bản đồ Brainstorm](README.md) | **Hoàn tất Nhánh A!** Chuyển sang **Nhánh B (Giao tiếp PC ↔ FPGA)**: [→ Bài 05: `uart_tx.v` & `uart_rx.v`](05-uart-tx-rx.md)
