# Nhánh D · Bài 10: `i2c_master.v` — Giao tiếp I2C Open-Drain 100 kHz & Cứu Bus 9 Xung

> **File mã nguồn:** [fpga/rtl/i2c_master.v](../../fpga/rtl/i2c_master.v) (220 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 01 (Gốc rễ)` ──▶ **`Bài 10 (i2c_master.v)`** ──▶ `Bài 11 (lcd1602_i2c.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01, 02, 05)
- **Trạng thái thả nổi `1'bz` (High-Z)** từ Bài 01 — đây là bài bạn thấy nó phát huy sức mạnh thực sự!
- **Đồng bộ 2-FF (`sda_sync <= {sda_sync[0], sda_in}`)** từ Bài 02 `debounce.v` — dùng để đọc bit `ACK/NACK` từ mạch LCD trả về an toàn.
- **Máy trạng thái FSM** từ Bài 05 `uart_rx.v` — lần này là FSM 6 trạng thái kết hợp bộ đếm 4 pha (`phase = 0..3`) cho mỗi bit I2C.

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Giao tiếp cực máng hở (Open-Drain):** Tại sao Master và Slave có thể cùng nói chuyện trên 1 sợi dây `SDA` mà không bao giờ chập nguồn `3.3V` với `0V`!
2. **Giao thức I2C 100 kHz ghi 1 byte:** `START` → `{7-bit địa chỉ, 0 (Write)}` → `ACK` → `8-bit dữ liệu` → `ACK` → `STOP`.
3. **Kỹ thuật chia 1 bit thành 4 góc phần tư (`phase = 0, 1, 2, 3`)** để bảo đảm quy tắc sống còn của I2C: *"SDA chỉ được phép thay đổi khi SCL đang ở mức THẤP (`0`), trừ duy nhất lúc START và STOP!"*
4. **Cứu bus bị treo (Bus Recovery — 9 xung SCL):** Chuẩn NXP I2C giúp màn hình LCD không bao giờ bị đơ sau khi bạn bấm nút Reset `BTNC` giữa chừng!

---

## 3. Hiểu Open-Drain trong 30 giây: Quy tắc "Chỉ được kéo xuống, không được đẩy lên!"

Hãy tưởng tượng sợi dây `SDA` có một chiếc lò xo (điện trở kéo lên 3.3V — pull-up) luôn kéo nó lên mức **`1` (3.3V)**.
- Khi FPGA muốn phát mức **`0`**: nó đặt **`sda_oe = 1`** → đóng công tắc nối dây xuống `GND` (`0V`).
- Khi FPGA muốn phát mức **`1`** (hoặc nhường dây cho LCD trả lời `ACK`): nó đặt **`sda_oe = 0`** → **thả tay ra (`1'bz`)** để điện trở kéo lên tự kéo dây lên `3.3V`!
- **Lợi ích:** Nếu FPGA thả tay (`sda_oe = 0`) mà chip LCD kéo dây xuống `0` (gửi tín hiệu **ACK = "Em đã nhận được!"**), hai bên **không bao giờ đánh nhau gây chập cháy chân chip**!

*(Lưu ý dấu ngược dễ nhầm: `oe = 1` là **kéo dây xuống `0`**, còn `oe = 0` là **thả dây lên `1`**!)*

---

## 4. Cấu trúc 1 gói ghi I2C & Nhịp 4 pha (`QUARTER_CLKS = 250`)

- Tốc độ I2C chuẩn = `100 kHz` → 1 bit dài `10 µs` = `1000` chu kỳ clock `100 MHz`.
- Ta chia 1 bit thành **4 pha bằng nhau**, mỗi pha **`QUARTER_CLKS = 250` clock** (`2.5 µs`):

```text
Mỗi bit truyền (S_SEND_BIT):
         Pha 0 (2.5us)   Pha 1 (2.5us)   Pha 2 (2.5us)   Pha 3 (2.5us)
SCL:    _____0_____    ┌──────1──────┬──────1──────┐    _____0_____
SDA:    [Đổi bit mới]   [Giữ nguyên — Slave đọc ở đây!]  [Chuẩn bị bit sau]
        (scl_oe = 1)    (scl_oe = 0)  (scl_oe = 0)      (scl_oe = 1)
```

Nhìn hình trên bạn thấy ngay vẻ đẹp của thiết kế **4 pha**:
- Pha 0: `SCL` đang thấp (`scl_oe = 1`), đổi `SDA` an toàn.
- Pha 1 & Pha 2: `SCL` thả lên cao (`scl_oe = 0`) suốt `5 µs` → chip PCF8574 đọc bit cực kỳ ổn định!
- Pha 3: kéo `SCL` xuống thấp (`scl_oe = 1`) chuẩn bị cho bit tiếp theo!

---

## 5. Mổ xẻ từng đoạn code trong `fpga/rtl/i2c_master.v`

### Phần 1: Cổng giao tiếp & 6 trạng thái FSM (Dòng 13–52)
```verilog
module i2c_master #(
    parameter QUARTER_CLKS = 250
)(
    input  wire       clk, rst,
    input  wire       start,     // Xung 1 clk: bat dau ghi 1 byte toi 'addr'
    input  wire       recover,   // Xung 1 clk: phat 9 xung SCL cuu bus bi ket
    input  wire [6:0] addr,      // Dia chi I2C 7-bit (7'h27 hoac 7'h3F)
    input  wire [7:0] data,      // 1 byte gui ra 8 chan P0..P7 cua PCF8574
    output reg        busy,
    output reg        done,      // Xung 1 clk khi giao dich hoan tat
    output reg        ack_err,   // 1 = Slave KHONG tra loi (NACK), 0 = ACK OK!
    output reg        scl_oe,    // 1 = keo SCL xuong 0, 0 = tha noi (1'bz)
    output reg        sda_oe,    // 1 = keo SDA xuong 0, 0 = tha noi (1'bz)
    input  wire       sda_in     // Doc lai muc dien ap that tren day SDA
);
```
6 trạng thái FSM:
- `S_IDLE (0)`: Nghỉ, thả cả 2 dây lên cao (`scl_oe = 0, sda_oe = 0`).
- `S_REC_CLK (1)`: Phát 9 xung `SCL` với `SDA` thả nổi để giải thoát slave bị kẹt.
- `S_START (2)`: Tạo điều kiện **START** (`SDA` tụt `1 → 0` trong lúc `SCL` đang giữ cao `1`).
- `S_SEND_BIT (3)`: Đẩy lần lượt 8 bit từ `bit_idx = 7` xuống `0` (MSB trước!).
- `S_GET_ACK (4)`: Thả dây `SDA` ở nhịp thứ 9 để đọc `ACK` từ slave.
- `S_STOP (5)`: Tạo điều kiện **STOP** (`SDA` nhảy `0 → 1` trong lúc `SCL` đang giữ cao `1`).

### Phần 2: Nhận lệnh ở `S_IDLE` (Dòng 74–95)
```verilog
                if (recover) begin
                    busy    <= 1'b1;
                    ack_err <= 1'b0;
                    rec_cnt <= 4'd0;
                    state   <= S_REC_CLK;
                end else if (start) begin
                    busy       <= 1'b1;
                    ack_err    <= 1'b0;
                    shreg      <= {addr, 1'b0}; // Byte 1: 7-bit dia chi + 0 (Write)
                    data_lat   <= data;         // Cat giu byte 2 (du lieu)
                    byte_phase <= 1'b0;         // 0 = dang gui dia chi, 1 = dang gui data
                    bit_idx    <= 3'd7;         // Gui MSB truoc
                    state      <= S_START;
                end
```
- **Mẹo dùng chung `S_SEND_BIT` cho cả 2 byte nhờ biến `byte_phase`:**
  - Ban đầu `byte_phase = 0`, `shreg = {addr, 1'b0}` (byte địa chỉ + bit R/W=0 nghĩa là Ghi).
  - Gửi xong 8 bit địa chỉ và nhận `ACK` thành công → `byte_phase` bật lên `1`, nạp `shreg <= data_lat` rồi quay lại chính trạng thái `S_SEND_BIT` để gửi byte dữ liệu thứ 2! Quá tiết kiệm code và mạch!

### Phần 3: `S_REC_CLK` — Cứu bus I2C bằng 9 xung SCL (Dòng 99–115)
- Tại sao cần trạng thái này? Giả sử bạn bấm nút Reset `BTNC` trên Basys 3 đúng lúc chip LCD PCF8574 đang kéo `SDA = 0` để gửi ACK. Chip LCD **không có chân Reset** — nó sẽ giữ `SDA = 0` mãi mãi chờ xung clock tiếp theo, làm bus I2C bị "đóng băng" hoàn toàn!
- Phát **9 xung SCL** (`rec_cnt = 0..8`) trong khi `sda_oe = 0` ép chip LCD hoàn thành nốt byte dở dang và thả `SDA` ra, rồi chuyển sang `S_STOP` để đưa bus về trạng thái sạch tinh!

### Phần 4: `S_START`, `S_SEND_BIT`, `S_GET_ACK`, `S_STOP` (Dòng 118–210)
- **`S_START` (`Dòng 118–131`):**
  - Pha 0: `SDA=1, SCL=1`.
  - Pha 1 & 2: `SDA=0 (sda_oe=1)` trong khi `SCL=1` → **đây chính là tín hiệu START của I2C!**
  - Pha 3: kéo `SCL=0` rồi sang `S_SEND_BIT`.
- **`S_SEND_BIT` (`Dòng 134–159`):**
  - Pha 0: `sda_oe <= ~shreg[bit_idx];` — chú ý dấu `~`! Muốn phát bit `1` → thả nổi (`sda_oe = 0`); muốn phát bit `0` → kéo xuống (`sda_oe = 1`).
  - Hết `bit_idx == 0` → chuyển sang `S_GET_ACK`.
- **`S_GET_ACK` (`Dòng 162–193`):**
  - Pha 0: `sda_oe <= 1'b0;` (thả tay ra nhường dây cho LCD!).
  - Pha 1: thả `SCL` lên cao.
  - **Pha 2 (`Dòng 174`):** `if (sda_s) ack_err <= 1'b1;` — Nếu LCD có mặt và nhận đúng địa chỉ, nó sẽ kéo `SDA` xuống `0` (`sda_s == 0` → ACK tốt!). Nếu không có LCD (hoặc sai địa chỉ, ví dụ dò `0x27` trên mạch `0x3F`), không ai kéo dây nên điện trở kéo lên giữ `sda_s == 1` → bật cờ **`ack_err <= 1'b1` (NACK!)**.
  - Pha 3: Nếu `ack_err == 1` → dừng ngay sang `S_STOP` (không phí thời gian gửi byte data). Nếu ACK tốt và mới xong byte địa chỉ (`!byte_phase`) → nạp `shreg <= data_lat`, `byte_phase <= 1`, quay lại `S_SEND_BIT`. Nếu xong cả byte data → sang `S_STOP`.
- **`S_STOP` (`Dòng 196–210`):**
  - Pha 0: `SDA=0, SCL=0`.
  - Pha 1: `SCL` lên `1` trước trong khi `SDA` vẫn `0`.
  - Pha 2: `SDA` thả lên `1` trong khi `SCL` đang `1` → **đây chính là tín hiệu STOP!**
  - Pha 3: tắt `busy <= 0`, nháy xung **`done <= 1`**, quay về `S_IDLE`!

---

## 6. Tự kiểm tra & Câu hỏi giám khảo
1. **Tại sao trong `S_SEND_BIT` ta viết `sda_oe <= ~shreg[bit_idx]` có dấu đảo `~`?**
   > *Trả lời:* Vì `sda_oe = 1` nghĩa là kéo dây xuống `0V` (phát bit `0`), còn `sda_oe = 0` là thả dây lên `3.3V` qua pull-up (phát bit `1`). Nên `sda_oe` luôn ngược với giá trị bit logic muốn gửi.
2. **Làm sao `lcd1602_i2c.v` (Bài 11) biết được module LCD ở địa chỉ `0x27` hay `0x3F` nhờ `i2c_master.v`?**
   > *Trả lời:* Nó gọi `i2c_master` gửi thử tới `7'h27` rồi kiểm tra cờ `ack_err` khi `done = 1`. Nếu `ack_err == 0` nghĩa là địa chỉ `0x27` đã trả lời ACK; nếu `ack_err == 1` (NACK) thì chuyển sang thử `7'h3F`!

---

## Điều hướng Cây Brainstorm
- [← Bài 01: Gốc rễ Verilog](01-goc-re-verilog.md) | [↑ Bản đồ Brainstorm](README.md) | [→ Bài 11: `lcd1602_i2c.v` — Tự dò địa chỉ, Double-Buffer & Khởi tạo HD44780](11-lcd1602-i2c.md)
