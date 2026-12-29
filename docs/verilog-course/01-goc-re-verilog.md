# Bài 01 (Gốc rễ): Tư duy phần cứng FPGA & 10 khái niệm Verilog cốt lõi

> **Vị trí trên cây Brainstorm:** GỐC RỄ (Root) — Mọi nhánh A, B, C, D phía sau đều mọc ra từ bài này.
> **Yêu cầu đầu vào:** Không cần biết gì về Verilog hay thiết kế vi mạch. Chỉ cần biết sơ qua `0` và `1`.

---

## 1. Điều quan trọng nhất trước khi đọc dòng code đầu tiên: Verilog KHÔNG PHẢI Python hay C!

Nếu bạn từng thấy code Python hay C, CPU sẽ chạy **từng dòng một từ trên xuống dưới**.

**Verilog thì hoàn toàn ngược lại:** Bạn KHÔNG viết chương trình để CPU chạy, mà bạn đang **mô tả sơ đồ dây điện và các con chip logic** để Vivado "đúc" thành **mạch điện vật lý thật** bên trong chip FPGA Artix-7 trên bo Basys 3!

- Trong FPGA Basys 3, **tất cả các khối đều chạy SONG SONG cùng một lúc**:
  - Khối đọc Micro I2S chạy liên tục.
  - Khối phát Loa I2S chạy liên tục.
  - Khối nhận/gửi UART 2 Mbaud chạy liên tục.
  - Khối quét 4 số LED 7 đoạn chạy liên tục.
  - Khối điều khiển màn hình LCD1602 chạy liên tục.
- Không ai phải "đợi" ai như CPU 1 nhân! Đó là lý do FPGA làm âm thanh song công cực mượt, không bao giờ khựng hình.

---

## 2. 10 khái niệm gốc rễ xuất hiện trong MỌI file `.v` của dự án

Chỉ cần nắm chắc 10 viên gạch này, bạn đã đọc hiểu được hơn 80% cú pháp của tất cả 12 file Verilog trong dự án!

### Khái niệm 1: `module ... endmodule` — Một "con IC / hộp đen"
Mỗi file `.v` mô tả một "hộp đen" phần cứng gọi là `module`, có các chân cắm đầu vào (`input`) và đầu ra (`output`):

```verilog
module ten_khoi #(
    parameter SO_THAM_SO = 50     // Cấu hình cố định trước khi nạp mạch
)(
    input  wire       clk,        // Chân vào 1 bit
    input  wire [7:0] data_in,    // Chân vào 8 bit (1 bus gồm 8 sợi dây)
    output reg        done        // Chân ra 1 bit (có nhớ giá trị)
);
    // ... mạch điện bên trong hộp đen ...
endmodule
```

- `parameter` giống như **thông số đặt hàng trước khi đúc chip** (ví dụ: đúc bộ đếm 10 ms khi chạy thật, nhưng khi mô phỏng chỉ đếm 4 nhịp cho nhanh).
- `localparam` là **hằng số nội bộ** bên trong module, bên ngoài không sửa được.

---

### Khái niệm 2: `wire` vs `reg` — "Sợi dây đồng" vs "Ô nhớ (Flip-Flop)"
Đây là chỗ người mới dễ nhầm nhất, nhưng thực ra siêu đơn giản:

| Loại | Bản chất phần cứng | Cách dùng trong dự án |
|---|---|---|
| `wire` | **Sợi dây đồng trần** — không nhớ được gì. Điện đầu vào đổi là đầu ra đổi ngay lập tức. | Dùng với lệnh `assign a = b & c;` hoặc để nối chân giữa 2 module con. |
| `reg` | Thường là **ô nhớ Flip-Flop** — giữ nguyên giá trị cũ cho tới khi có nhịp đồng hồ (`posedge clk`) bảo nó cập nhật giá trị mới. *(Ngoại lệ: khi viết trong `always @(*)`, `reg` chỉ là quy ước cú pháp của Verilog, thực chất tổng hợp ra mạch tổ hợp không có nhớ.)* | Dùng bên trong khối `always @(posedge clk)` (có nhớ) hoặc `always @(*)` (tổ hợp). |

---

### Khái niệm 3: Clock (`clk` = 100 MHz) & Reset (`rst`) — "Nhịp tim" của toàn bộ FPGA
- Trên Basys 3 có một bộ dao động thạch anh cấp xung vuông **100 MHz** vào chân `W5` (`clk`).
- `100 MHz` nghĩa là trong **1 giây**, xung `clk` nhảy từ `0 → 1` đúng **100.000.000 lần**!
  - 1 chu kỳ clock = `1 / 100.000.000` giây = **10 ns** (10 phần tỷ giây).
  - Muốn đợi **1 ms** → đếm `100.000` chu kỳ clock.
  - Muốn đợi **10 ms** → đếm `1.000.000` chu kỳ clock (bạn sẽ gặp ngay số này ở Bài 02 `debounce.v`!).
- **`posedge clk`** nghĩa là **sườn lên của xung clock** (khoảnh khắc `clk` vừa bật từ `0` lên `1`). Tất cả Flip-Flop trong dự án chỉ thay đổi trạng thái đúng vào sườn lên này — giống cả dàn nhạc cùng đánh một nhịp theo gậy chỉ huy!
- **`rst` (Reset)**: Khi bạn bấm nút giữa `BTNC` trên Basys 3, `rst = 1`, mọi ô nhớ lập tức quay về giá trị sạch ban đầu (`0`, trạng thái nghỉ `IDLE`).

---

### Khái niệm 4: Cách viết số nhị phân / thập lục phân & Độ rộng bit
Trong phần cứng, số bit là tối quan trọng vì nó quyết định số sợi dây đồng thực tế! Cú pháp chuẩn:
```text
<số_bit>'<hệ_cơ_số><giá_trị>
```
Ví dụ xuất hiện đầy trong dự án:
- `1'b0`, `1'b1`: 1 bit nhị phân (`b` = binary), giá trị 0 hoặc 1.
- `2'b11`: 2 bit nhị phân = `11` (= 3).
- `4'd9`: 4 bit thập phân (`d` = decimal) = số 9 (`1001`).
- `8'h4B`: 8 bit thập lục phân (`h` = hex) = `0100_1011` (mã ASCII chữ `'K'`, byte Credit của dự án!).
- `24'sd0`: 24 bit **có dấu** (`s` = signed), giá trị 0.
- Dấu gạch dưới `_` trong `1_000_000` hay `7'b100_0000` chỉ để **người đọc dễ nhìn**, Verilog bỏ qua nó.

---

### Khái niệm 5: Bus bit `[MSB:LSB]`, Cắt bit (Slicing) & Ghép bit (Concatenation `{ }`)
Một tín hiệu nhiều bit gọi là **vector (bus)**:
```verilog
reg [7:0] rx_data;   // 8 sợi dây đánh số từ bit 7 (trái nhất, MSB) đến bit 0 (phải nhất, LSB)
```
- **Lấy 1 bit:** `rx_data[7]` là bit cao nhất (bit dấu / bit đánh dấu đầu gói âm thanh trong dự án!).
- **Cắt 1 đoạn bit:** `hold[23:17]` lấy 7 bit từ bit 23 xuống bit 17.
- **Ghép nhiều mảnh thành 1 bus lớn bằng dấu ngoặc nhọn `{ , }`:**
  ```verilog
  {1'b1, hold[23:17]}      // Ghép 1 bit '1' ở đầu + 7 bit dữ liệu = thành 1 byte 8 bit!
  {sync[0], sig_in}        // Dịch sang trái 1 bit: bit cũ đẩy lên vị trí 1, bit mới nhét vào vị trí 0!
  ```
  > Phép ghép `{...}` là "vũ khí bí mật" của Verilog — bạn sẽ thấy nó xuất hiện trong **tất cả 12 file** của dự án để dịch bit (shift register) và đóng gói UART/I2S/I2C!

---

### Khái niệm 6: Hai loại khối mạch — Mạch tổ hợp (`assign` / `always @*`) vs Mạch tuần tự (`always @(posedge clk)`)

1. **Mạch tổ hợp (Combinational)** — *Không có nhớ, tính tức thì*:
   ```verilog
   wire tick = (div_cnt == CLK_DIV_HALF - 1);   // Hoặc: assign busy = active;
   ```
   Bất cứ lúc nào `div_cnt` bằng `15`, dây `tick` bật lên `1` ngay lập tức; sang `0` là `tick` tắt về `0` ngay.
   Khi logic nhiều nhánh `if`/`case` hơn, ta viết `always @(*)`:
   ```verilog
   always @(*) begin
       case (dig_sel)
           2'd0: an = 4'b1110;
           2'd1: an = 4'b1101;
           ...
       endcase
   end
   ```

2. **Mạch tuần tự (Sequential)** — *Có ô nhớ Flip-Flop, chỉ cập nhật khi có `posedge clk`*:
   ```verilog
   always @(posedge clk) begin
       if (rst)
           cnt <= 0;
       else
           cnt <= cnt + 1'b1;
   end
   ```

---

### Khái niệm 7: QUY TẮC VÀNG — `<=` (Non-blocking) vs `=` (Blocking)
Rất nhiều người mới bị bug chết người vì lẫn hai dấu này. Hãy nhớ đúng 2 câu:

- **Trong `always @(posedge clk)` (mạch có nhớ) → LUÔN DÙNG `<=` (gán đồng thời)!**
  - Nghĩa là: ở khoảnh khắc sườn lên `clk`, **tất cả vế phải được đọc cùng một lúc trước**, rồi **tất cả vế trái mới đồng loạt cập nhật** ở cuối nhịp.
  - Ví dụ kinh điển:
    ```verilog
    a <= b;
    b <= a;   // Hoán đổi giá trị của a và b trong ĐÚNG 1 nhịp clock!
    ```
  - Và một chiêu cực hay dùng khắp dự án — **Tạo xung rộng đúng 1 chu kỳ clock (1-cycle pulse)**:
    ```verilog
    always @(posedge clk) begin
        valid <= 1'b0;          // Mặc định mỗi nhịp đặt về 0
        if (xong_viec)
            valid <= 1'b1;      // Nếu vừa xong việc -> ghi đè thành 1 (chỉ đúng nhịp này!)
    end
    ```
    Trong cùng 1 khối `always`, lệnh gán `<=` đứng **sau cùng** sẽ thắng. Nên ở nhịp `xong_viec == 1`, `valid` bật lên `1`; sang nhịp ngay sau đó, `valid` tự động rơi về `0`!

- **Trong `always @(*)` (mạch tổ hợp) và `function` → LUÔN DÙNG `=` (gán tuần tự tức thì)!**

---

### Khái niệm 8: Các toán tử thao tác bit cực hay gặp trong dự án
| Ký hiệu | Ý nghĩa | Ví dụ thật trong VoiceBridge |
|---|---|---|
| `~a` | Đảo từng bit (NOT): `0→1`, `1→0` | `assign amp_sd = ~rst;` (bật ampli khi KHÔNG reset) |
| `!a` | Phủ định logic (0 → 1, khác 0 → 0) | `if (!r)` (nếu chân RX xuống mức 0) |
| `a & b`, `a \| b`, `a ^ b` | AND, OR, XOR từng bit | `do_wr = wr_en & ~full & enable;` |
| `&x` (1 ngôi) | **AND thu gọn**: bằng `1` CHỈ KHI **tất cả** bit của `x` đều là `1`! | `credit = do_rd & (&rd_cnt);` (khi `rd_cnt` đạt `8'b1111_1111 = 255`!) |
| `\|x` (1 ngôi) | **OR thu gọn**: bằng `1` nếu **ít nhất 1 bit** của `x` là `1`! | `bar[i] = \|peak[23:10];` (kiểm tra biên độ có vượt ngưỡng không!) |
| `x >> n` | Dịch phải `n` bit = **chia cho $2^n$** (không tốn mạch chia!) | `peak >> 12` = chia `peak` cho 4096! |
| `cond ? A : B` | Bộ chọn kênh (MUX): nếu `cond` đúng lấy `A`, sai lấy `B` | `mic_sample = sw0_db ? right_data : left_data;` |

---

### Khái niệm 9: `$clog2(N)` — Tự tính số bit cần thiết cho bộ đếm
- `$clog2(N)` là **hàm tính $\lceil \log_2(N) \rceil$ lúc biên dịch** (không tạo mạch toán học).
- Ví dụ: muốn đếm đến `50` (`CLKS_PER_BIT = 50`) → `$clog2(50) = 6` vì $2^5 = 32 < 50 \le 64 = 2^6$. Vậy bộ đếm chỉ cần khai báo `reg [5:0] cnt;` (6 Flip-Flop, không thừa không thiếu!).

---

### Khái niệm 10: Active-Low & Trạng thái trở kháng cao `1'bz`
1. **Active-Low (tích cực mức thấp):**
   - Bình thường `1 = bật`, `0 = tắt` (Active-High, như `LED0..15` trên Basys 3).
   - Riêng **LED 7 đoạn** trên Basys 3 được nối cực dương chung (Common Anode), nên **`0` mới làm LED sáng**, còn `1` là tắt! (Bạn sẽ gặp ở Bài 04 `seven_seg_ctrl.v`.)
2. **Trạng thái `1'bz` (High-Z = thả nổi / ngắt kết nối):**
   - Ngoài `0` (0V) và `1` (3.3V), chân FPGA còn có trạng thái **`1'bz`**: ngắt bộ lái đầu ra giống như **rút tay ra khỏi sợi dây**, để điện trở kéo lên (pull-up) tự kéo dây lên 3.3V hoặc cho thiết bị khác kéo xuống 0V mà không bị chập nguồn!
   - Đây là nền tảng của chuẩn **I2C Open-Drain** (bạn sẽ gặp ở Bài 10 `i2c_master.v` và Bài 12 `voicebridge_top.v`).

---

## 3. Tự kiểm tra nhanh trước khi rẽ nhánh

1. Tại sao trong `always @(posedge clk)` ta dùng `<=` thay vì `=`?
   > *Gợi ý:* Vì tất cả Flip-Flop cập nhật đồng thời đúng sườn lên clock; `<=` mô tả đúng hành vi đọc giá trị cũ cùng lúc rồi chốt giá trị mới.
2. Nếu `cnt` là thanh ghi 8 bit `8'b1111_1111` (255), biểu thức `&cnt` cho ra giá trị mấy?
   > *Gợi ý:* Bằng `1'b1` (vì tất cả 8 bit đều là `1`). Chỉ cần 1 bit bằng `0` thì `&cnt` lập tức thành `1'b0`.
3. Một xung clock `100 MHz` dài bao nhiêu nanô-giây (`ns`)?
   > *Gợi ý:* $1 / 100\,000\,000\text{ s} = 10\text{ ns}$.

---

## Điều hướng Cây Brainstorm
- [↑ Quay về Bản đồ Brainstorm](README.md)
- **Bắt đầu Nhánh A (dễ nhất — khuyên học trước):** [→ Bài 02: `debounce.v` — Đồng bộ & Chống rung nút bấm](02-debounce.md)
- **Hoặc nhảy tới gốc các nhánh khác:** [Nhánh B · Bài 05 UART](05-uart-tx-rx.md) | [Nhánh C · Bài 09 I2S](09-i2s-master.md) | [Nhánh D · Bài 10 I2C](10-i2c-master.md)
