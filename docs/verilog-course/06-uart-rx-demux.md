# Nhánh B · Bài 06: `uart_rx_demux.v` — Giải mã Giao thức Tự Đồng Bộ & Tách Gói Tin

> **File mã nguồn:** [fpga/rtl/uart_rx_demux.v](../../fpga/rtl/uart_rx_demux.v) (162 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 01` ──▶ `Bài 05 (uart_rx.v)` ──▶ **`Bài 06 (uart_rx_demux.v)`** ──▶ `Bài 07 (audio_player.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01 & Bài 05)
- Từ Bài 05 `uart_rx.v`: mỗi khi laptop gửi xong 1 byte, `uart_rx` xuất `rx_data[7:0]` và nháy xung 1 chu kỳ `rx_valid = 1`.
- Từ Bài 05: tư duy máy trạng thái **FSM** (`case (pst)`).
- Từ Bài 01: tạo xung 1 chu kỳ (`audio_valid <= 1'b0; ... if (...) audio_valid <= 1'b1;`) và ghép bit `{b0, b1, rx_data[6:0], 3'b000}`.

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Thiết kế giao thức ghép kênh (Multiplexing) trên 1 sợi dây UART duy nhất:** Vừa truyền âm thanh loa 48.8 kHz, vừa đẩy chữ LCD 32 ký tự, vừa điều khiển LED 7 đoạn & độ trễ mà **không bao giờ va chạm nhau**!
2. **Cơ chế tự đồng bộ tức thì (Self-Synchronizing Framing):** Dùng duy nhất **bit cao nhất `rx_data[7]`** làm "đèn còi ưu tiên" cho âm thanh.
3. **FSM 7 trạng thái** và bộ lọc làm sạch ký tự ASCII (`lcd_char`).

---

## 3. Bài toán thực tế: 1 sợi dây `RsRx` làm sao chở 4 loại hàng khác nhau?

Trên cáp micro-USB chỉ có **duy nhất 1 luồng byte** đi từ Laptop → Basys 3 (`RsRx`), nhưng ta cần gửi tới **4 loại dữ liệu**:
1. **Mẫu âm thanh 21-bit** để phát ra loa MAX98357A (chiếm ~99% băng thông).
2. **Lệnh xóa bộ đệm loa (`Flush`)** khi bắt đầu/dừng phát.
3. **32 ký tự chữ tiếng Anh** để hiện lên màn hình LCD1602.
4. **Trạng thái & độ trễ** (`rEC`, `trAn`, `PLAy`, `1.42` giây) cho LED 7 đoạn.

**Chiêu cực khéo của giao thức VoiceBridge:** Chia toàn bộ 256 giá trị của 1 byte (`0x00..0xFF`) thành 2 nửa dựa theo **bit số 7 (`rx_data[7]`)**:
- **Nửa trên (`0x80..0xFF`, tức `bit[7] == 1`)**: **CHỈ DÀNH DUY NHẤT cho byte đầu tiên của mẫu âm thanh!**
- **Nửa dưới (`0x00..0x7F`, tức `bit[7] == 0`)**: Dùng cho byte 2 & byte 3 của âm thanh, VÀ cho mọi lệnh điều khiển (`0x7F`, `0x7E`, `0x7C`, `0x7B`) cùng dữ liệu ASCII (`0x20..0x7D`)!

| Loại gói tin | Cấu trúc byte gửi từ Laptop | Bit 7 |
|---|---|---|
| **Mẫu âm thanh 21-bit** | `[1 s23..s17]` `[0 s16..s10]` `[0 s9..s3]` | `1`, `0`, `0` |
| **Xóa FIFO loa (Flush)** | `0x7F` (1 byte) | `0` |
| **Cập nhật LCD1602** | `0x7E` + 32 byte ASCII (`0x20..0x7D`) | toàn `0` |
| **Đổi trạng thái 7-seg** | `0x7C` + 1 byte `{0,0,0, dir, vad, state[2:0]}` | toàn `0` |
| **Cập nhật độ trễ 7-seg** | `0x7B` + 1 byte `sec (0..99)` + 1 byte `csec (0..99)` | toàn `0` |

> **Điều kỳ diệu:** Nhờ quy tắc này, nếu cáp USB bị nhiễu mất 1 byte giữa chừng (kể cả khi đang gửi dở gói LCD!), ngay khi gặp byte âm thanh mới có `bit[7] == 1`, bộ tách lập tức **bỏ qua gói hỏng và khớp lại đúng nhịp 100%**!

---

## 4. Mổ xẻ từng đoạn code trong `fpga/rtl/uart_rx_demux.v`

### Phần 1: Các hằng số lệnh & 7 trạng thái FSM (Dòng 40–58)
```verilog
    localparam [7:0] CMD_FLUSH = 8'h7F,
                     CMD_LCD   = 8'h7E,
                     CMD_STAT  = 8'h7C,
                     CMD_LAT   = 8'h7B;

    localparam [2:0] P_IDLE = 3'd0,   // Dang cho lenh hoac dau goi moi
                     P_AUD1 = 3'd1,   // Da nhan byte 0 am thanh -> cho byte 1
                     P_AUD2 = 3'd2,   // Da nhan byte 1 am thanh -> cho byte 2
                     P_LCD  = 3'd3,   // Dang hung 32 ky tu LCD (lcd_idx = 0..31)
                     P_STAT = 3'd4,   // Cho 1 byte trang thai
                     P_LAT0 = 3'd5,   // Cho byte phan giay (sec)
                     P_LAT1 = 3'd6;   // Cho byte phan tram giay (csec)

    wire [7:0] lcd_char = (rx_data < 8'h20 || rx_data > 8'h7D) ? 8'h20 : rx_data;
```
- `lcd_char`: Mạch bảo vệ phần cứng — nếu laptop lỡ gửi ký tự điều khiển lạ ngoài bảng ASCII in được (`0x20..0x7D`), tự động biến nó thành dấu cách `8'h20` (`' '`) để màn LCD1602 không bao giờ hiện ký tự rác!

### Phần 2: Nhánh ưu tiên tự đồng bộ `if (rx_data[7])` (Dòng 81–91)
```verilog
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
                    case (pst) ...
```
- 4 dòng đầu (81–84) là mẹo **xung 1 chu kỳ** (ôn lại Bài 01!): mọi tín hiệu strobe (`audio_valid`, `audio_flush`, `lcd_wr_en`, `lcd_commit`) chỉ nháy lên `1` đúng 1 nhịp clock rồi tự về `0`.
- Kiểm tra `if (rx_data[7])` đặt **NGOÀI** `case (pst)`: bất kể đang ở trạng thái nào (`P_IDLE`, `P_AUD1`, `P_LCD`, `P_STAT`...), hễ thấy `bit 7 = 1` là lập tức nạp `b0` và nhảy về `P_AUD1`! (Bạn sẽ thấy testbench `tb_audio_player.v` ở Bài 13 cố tình bắn âm thanh cắt ngang giữa gói LCD để chứng minh `lcd_commit` không bị kích sai và mẫu âm thanh vẫn đúng!)

### Phần 3: Tái tạo mẫu âm thanh 24-bit từ 3 byte 7-bit (Dòng 106–115)
```verilog
                        P_AUD1: begin
                            b1  <= rx_data[6:0];
                            pst <= P_AUD2;
                        end

                        P_AUD2: begin
                            audio_data  <= {b0, b1, rx_data[6:0], 3'b000};
                            audio_valid <= 1'b1;
                            pst         <= P_IDLE;
                        end
```
- Đếm đúng số bit ghép: `7 (b0) + 7 (b1) + 7 (rx_data[6:0]) + 3 (3'b000) = 24 bit`!
- Tại sao lại truyền 21 bit rồi đệm 3 bit `0` ở đuôi? Vì 3 bit thấp nhất của mẫu 24-bit nằm ở mức `-126 dB` (thấp hơn nền nhiễu điện tử, tai người không thể nghe thấy), còn việc bỏ 3 bit này giúp nhét vừa khít mỗi mẫu vào đúng 3 byte 7-bit payload (chừa lại bit 7 cho giao thức tự đồng bộ!).

### Phần 4: Ghi lần lượt 32 ký tự LCD & phát `lcd_commit` (Dòng 117–128)
```verilog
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
```
- Khi nhận ký tự `0..30`: chỉ bật `lcd_wr_en = 1` để ghi vào bộ nhớ nháp (`stage_mem` ở Bài 11 `lcd1602_i2c.v`), màn hình thật chưa đổi gì.
- Đúng ký tự cuối cùng thứ 31 (`lcd_idx == 5'd31`): bật đồng thời cả `lcd_wr_en = 1` VÀ **`lcd_commit = 1`**, báo cho `lcd1602_i2c.v` chép nguyên 32 ký tự sang màn hình cùng lúc — không bao giờ bị nửa câu cũ nửa câu mới!

### Phần 5: Trạng thái & Độ trễ cho `seven_seg_ctrl.v` (Dòng 130–153)
- `P_STAT`: Bóc các bit `rx_data[2:0]` → `host_state`, `rx_data[3]` → `host_vad_active`, `rx_data[4]` → `host_dir_en2vi`, rồi về `P_IDLE`.
- `P_LAT0` → `P_LAT1`: Lưu tạm byte giây vào `lat_sec_tmp`, đợi nhận xong byte phần trăm giây rồi mới cập nhật **cả 2 cùng lúc** (`lat_sec` và `lat_csec`). Nếu gửi `0, 0` thì tắt `lat_valid <= 1'b0` để LED 7 đoạn quay lại chữ `rEdy` (ôn lại Bài 04!).

---

## 5. Tự kiểm tra & Câu hỏi giám khảo
1. **Vì sao không chọn ký tự `'~'` (`0x7E`) làm ký tự bình thường trên LCD?**
   > *Trả lời:* Vì `8'h7E` đã được dùng làm byte đánh dấu đầu lệnh `CMD_LCD` (`0x7E`), còn `8'h7F` là lệnh `CMD_FLUSH`. Do đó phía Python (`dsp.py` `to_lcd_ascii`) đổi `'~'` thành `'-'` và FPGA chỉ cho phép `0x20..0x7D`.
2. **Nếu laptop gửi lệnh `0x7E` + 10 ký tự rồi đột ngột gửi âm thanh (`bit 7 = 1`), màn LCD có bị hiện 10 ký tự dở dang đó không?**
   > *Trả lời:* Không! Vì 10 ký tự mới chỉ vào vùng nháp (`stage_mem`), chưa bao giờ tới `lcd_idx == 31` nên `lcd_commit` không phát xung; còn FSM nhảy ngay sang `P_AUD1` để nhận âm thanh bình thường.

---

## Điều hướng Cây Brainstorm
- [← Bài 05: `uart_tx.v` & `uart_rx.v`](05-uart-tx-rx.md) | [↑ Bản đồ Brainstorm](README.md) | [→ Bài 07: `audio_player.v` — Bộ đệm FIFO BRAM & Credit](07-audio-player.md)
