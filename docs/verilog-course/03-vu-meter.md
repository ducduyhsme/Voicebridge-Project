# Nhánh A · Bài 03: `vu_meter.v` — Đo âm lượng LED (Số bù 2, Dịch bit & `generate for`)

> **File mã nguồn:** [fpga/rtl/vu_meter.v](../../fpga/rtl/vu_meter.v) (38 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 01 (Gốc rễ)` ──▶ `Bài 02 (debounce.v)` ──▶ **`Bài 03 (vu_meter.v)`** ──▶ `Bài 04 (seven_seg_ctrl.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01 & Bài 02)
- `parameter` cấu hình module linh hoạt (giống `COUNT_MAX` ở Bài 02).
- `always @(posedge clk)` + `if (rst)` + `<=` (Bài 01 & 02).
- Toán tử 3 ngôi `cond ? A : B`, phép đảo bit `~`, dịch phải `>>`, và toán tử OR thu gọn `|` (Bài 01).

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Số có dấu bù 2 (Two's Complement)** trong âm thanh số 24-bit và cách lấy **trị tuyệt đối $|x|$** chỉ bằng 1 dòng mạch tổ hợp.
2. **Thuật toán giữ đỉnh & giảm dần (Peak-Hold + Exponential Decay)** dùng phép dịch bit `peak >> 12` (chia 4096 miễn phí, không cần nhân/chia thực!).
3. **Vòng lặp `generate for` + `genvar`**: Nhân bản tự động nhiều dây mạch song song trong phần cứng.
4. **Mẹo kiểm tra thang đo logarit (dB)** chỉ bằng phép OR các bit cao `|peak[23 : k]`.

---

## 3. Bức tranh thực tế: Làm sao biến sóng âm thanh thành 7 đèn LED nhún nhảy?

Âm thanh từ micro INMP441 (hoặc nhạc phát ra loa MAX98357A) là các con số **24-bit có dấu** dao động liên tục giữa **dương** và **âm** (như sóng hình sin, 48.828 mẫu mỗi giây):
- Nếu hiển thị trực tiếp lên LED, đèn sẽ chớp 48.828 lần/giây — mắt người không nhìn kịp (hoặc thấy mờ tịt).
- Hơn nữa, tai người cảm nhận độ to theo **thang logarit (dB)** chứ không tuyến tính: gấp đôi biên độ ≈ tăng **+6 dB**, gấp 4 biên độ ($2^2$) ≈ tăng **+12 dB**.

Vì vậy `vu_meter.v` làm đúng 3 việc siêu gọn:
1. **Lấy độ lớn (trị tuyệt đối `mag`):** biến giá trị âm thành dương.
2. **Bắt đỉnh & hạ từ từ (`peak`):** âm thanh to lên thì nhảy lên đỉnh ngay lập tức; khi im ắng thì tụt dần êm ái trong ~84 ms để mắt người nhìn thấy thanh LED "rơi mượt".
3. **Bật 7 đèn LED theo thang +12 dB/LED:** mỗi LED tương ứng dịch lên 2 bit ($2^2 = 4\times \approx 12\text{ dB}$).

---

## 4. Mổ xẻ từng dòng code trong `fpga/rtl/vu_meter.v`

### Phần 1: Cổng giao tiếp & tham số (Dòng 5–15)
```verilog
module vu_meter #(
    parameter N_LED     = 7,
    parameter FIRST_BIT = 8,
    parameter STEP      = 2
)(
    input  wire             clk,
    input  wire             rst,
    input  wire [23:0]      sample,      // mau 24 bit bu 2
    input  wire             valid,
    output wire [N_LED-1:0] bar
);
```
- `N_LED = 7`: Xuất ra thanh 7 đèn LED (`LED[6:0]` cho mic, `LED[14:8]` cho loa).
- `sample [23:0]`: Mẫu âm thanh 24-bit có dấu.
- `valid`: Xung rộng 1 chu kỳ clock báo "vừa có 1 mẫu âm thanh mới tinh đến rồi!" (48.828 lần/giây).
- `FIRST_BIT = 8`, `STEP = 2`: Ngưỡng sáng của LED thứ `i` là $2^{8 + 2i}$:
  - LED 0 sáng khi `peak` $\ge 2^8 = 256$
  - LED 1 sáng khi `peak` $\ge 2^{10} = 1\,024$ (+12 dB)
  - LED 2 sáng khi `peak` $\ge 2^{12} = 4\,096$ (+24 dB)
  - ...
  - LED 6 sáng khi `peak` $\ge 2^{20} = 1\,048\,576$ (+72 dB — sát đỉnh 24-bit!).

### Phần 2: Tính trị tuyệt đối số bù 2 trong 1 dòng (Dòng 17)
```verilog
    wire [23:0] mag = sample[23] ? (~sample + 24'd1) : sample;
```
- Trong biểu diễn **số có dấu bù 2 (2's complement)**:
  - Bit cao nhất `sample[23]` chính là **bit dấu**: `0` = số dương, `1` = số âm.
  - Muốn đổi dấu một số âm (ví dụ `-5` → `+5`), công thức bù 2 là: **đảo hết tất cả bit rồi cộng thêm 1** (`~sample + 1`).
- **Ví dụ dễ kiểm tra bằng tay (4 bit cho gọn):**
  - Số `-3` trong bù 2 là `4'b1101` (bit dấu = `1`).
  - Đảo bit: `~4'b1101 = 4'b0010` (= 2).
  - Cộng 1: `4'b0010 + 1 = 4'b0011` (= **+3**!).
- Vì đây là `wire` (mạch tổ hợp — ôn lại Bài 01!), `mag` luôn luôn là độ lớn dương của `sample` tức thì.

### Phần 3: Thanh ghi bắt đỉnh & rơi mượt theo hàm mũ (Dòng 19–29)
```verilog
    reg [23:0] peak = 24'd0;
    always @(posedge clk) begin
        if (rst)
            peak <= 24'd0;
        else if (valid) begin
            if (mag > peak)
                peak <= mag;
            else if (peak != 24'd0)
                peak <= peak - (peak >> 12) - 24'd1;   // giam dan ~84 ms
        end
    end
```
Đọc kỹ 3 nhánh bên trong `else if (valid)` (chỉ cập nhật mỗi khi có mẫu âm thanh mới — tức 48.828 lần/giây, chứ không cập nhật 100 triệu lần/giây!):
1. `if (mag > peak)`: Có âm thanh to hơn đỉnh hiện tại → **nhảy vọt lên `mag` ngay lập tức** (attack tức thời).
2. `else if (peak != 24'd0)`: Âm thanh đang nhỏ đi → giảm `peak` một chút:
   - `peak >> 12` nghĩa là `peak / 4096` (ôn lại Bài 01: dịch phải 12 bit tốn **0 cổng logic** trong FPGA, chỉ nối lệch dây!).
   - Mỗi mẫu giảm $\frac{1}{4096}$ giá trị hiện tại → hằng số thời gian rơi $\tau \approx \frac{4096}{48\,828\text{ Hz}} \approx \mathbf{83.9\text{ ms}}$!
   - **Tại sao phải trừ thêm `- 24'd1` ở cuối?**
     Hãy nghĩ xem: khi `peak` tụt xuống nhỏ hơn `4096` (ví dụ `peak = 3000`), phép dịch nguyên `3000 >> 12` sẽ bằng `0`! Nếu không có `- 24'd1`, `peak` sẽ bị kẹt mãi ở `3000` không bao giờ tắt về `0` được (LED0..1 sẽ sáng hoài kể cả khi phòng im phăng phắc!). Nhờ `- 24'd1`, nó rơi êm xuống tận `0` và tắt sạch đèn!

### Phần 4: `generate for` & phép OR thu gọn `|` bật 7 LED (Dòng 31–36)
```verilog
    genvar i;
    generate
        for (i = 0; i < N_LED; i = i + 1) begin : g_bar
            assign bar[i] = |peak[23:FIRST_BIT + STEP*i];
        end
    endgenerate
```
- **Lưu ý tư duy phần cứng:** Vòng `for` trong `generate` **KHÔNG chạy lần lượt lúc chip hoạt động**! Vivado sẽ "trải phẳng" (unroll) nó ngay lúc biên dịch thành **7 mạch song song riêng biệt**:
  - `i = 0`: `assign bar[0] = |peak[23:8];`  (bằng `1` nếu bất kỳ bit nào từ 8..23 bằng `1`, tức `peak >= 256`)
  - `i = 1`: `assign bar[1] = |peak[23:10];` (tức `peak >= 1024`)
  - `i = 2`: `assign bar[2] = |peak[23:12];` (tức `peak >= 4096`)
  - ...
  - `i = 6`: `assign bar[6] = |peak[23:20];` (tức `peak >= 1048576`)
- So với việc dùng 7 bộ so sánh 24-bit (`peak >= 24'd1048576`), việc dùng `|peak[23:k]` tiết kiệm hàng trăm LUT và chạy nhanh hơn nhiều!

---

## 5. Tự kiểm tra & Câu hỏi giám khảo
1. **Vì sao phải có điều kiện `else if (valid)` thay vì giảm `peak` ở mọi xung `clk` 100 MHz?**
   > *Trả lời:* Nếu giảm ở 100 MHz, thời gian rơi sẽ nhanh gấp ~2048 lần (chỉ còn 40 micro-giây!), mắt người không kịp thấy thanh LED sáng. Chờ xung `valid` (48.828 kHz) giúp thời gian rơi chuẩn ~84 ms.
2. **Tại sao phải trừ thêm `- 24'd1` trong dòng `peak <= peak - (peak >> 12) - 24'd1;`?**
   > *Trả lời:* Vì khi `peak < 4096`, phép dịch nguyên `peak >> 12` ra `0`; nếu không trừ thêm `1`, `peak` sẽ bị kẹt vĩnh viễn ở giá trị < 4096 và LED dưới không bao giờ tắt.
3. **Trong dự án này `vu_meter` được dùng mấy lần?**
   > *Trả lời:* **2 lần** trong `voicebridge_top.v`: `u_vu_mic` cho `LED[6:0]` (đầu vào mic) và `u_vu_play` cho `LED[14:8]` (âm thanh đang phát loa). Chính nhờ vậy ở bài debug loa, nhìn `LED[14:8]` ta biết ngay dữ liệu âm thanh có tới được FPGA hay chưa!

---

## Điều hướng Cây Brainstorm
- [← Bài 02: `debounce.v`](02-debounce.md) | [↑ Bản đồ Brainstorm](README.md) | [→ Bài 04: `seven_seg_ctrl.v` — Điều khiển 4 LED 7 đoạn](04-seven-seg-ctrl.md)
