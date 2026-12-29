# Nhánh B · Bài 08: `audio_uart_streamer.v` — Bộ phân xử gửi Mic + Credit + Telemetry

> **File mã nguồn:** [fpga/rtl/audio_uart_streamer.v](../../fpga/rtl/audio_uart_streamer.v) (157 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 05 (uart_tx.v)` + `Bài 07 (audio_player.v)` ──▶ **`Bài 08 (audio_uart_streamer.v)`** ──▶ `Bài 12 (voicebridge_top.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 05, 06, 07)
- Từ Bài 05 `uart_tx.v`: gửi 1 byte ở 2 Mbaud tốn đúng **500 chu kỳ clock** (`busy = 1` trong suốt 500 clock đó).
- Từ Bài 06 `uart_rx_demux.v`: quy tắc gói 3 byte tự đồng bộ `[1 s23..s17] [0 s16..s10] [0 s9..s3]` — chiều lên Laptop dùng **đúng định dạng đối xứng** này!
- Từ Bài 07 `audio_player.v`: cứ phát xong 256 mẫu loa, `audio_player` phát 1 xung `credit` nối vào chân `credit_req` của module này.
- Từ Bài 07: mẹo `case ({tang, giam})` để cộng/trừ cùng 1 nhịp không bao giờ mất xung (`credit_pending`).

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Bộ phân xử ưu tiên (Priority Arbiter):** Chia sẻ 1 đường truyền `uart_tx` cho **4 nguồn dữ liệu** mà không bao giờ chèn ngang làm rách gói 3 byte mic!
2. **Chứng minh băng thông toán học bằng cờ `ctrl_sent_this_frame`:** Đảm bảo tuyệt đối `1500 + 500 = 2000 < 2048` clock → **không bao giờ tràn mic (`overflow == 0`)**.
3. **Cơ chế gửi theo sự kiện + Nhịp tim (Change-Driven + Heartbeat Telemetry):** Báo nút bấm `BTNU/D/L/R` ngay lập tức khi có thay đổi, đồng thời tự gửi lại mỗi 100 ms / 500 ms phòng khi mới cắm cáp hoặc mở lại server Python.

---

## 3. Bài toán băng thông: 1 sợi dây `RsTx` chở 4 thứ cùng lúc có bị nghẽn không?

Trên chiều **FPGA → Laptop (`RsTx`)**, ta cần gửi 4 loại dữ liệu khác nhau:
1. **Gói mẫu mic 3 byte** (`48.828` lần/giây, tức cứ đúng **`2048` clock** có 1 mẫu mới):
   - Byte 0: `{1'b1, hold[23:17]}` (bit 7 = `1`!)
   - Byte 1: `{1'b0, hold[16:10]}`
   - Byte 2: `{1'b0, hold[9:3]}`
   - Thời gian gửi 3 byte = `3 × 500 = 1500` chu kỳ clock.
2. **Byte Credit `0x4B` (`0100_1011`)**: báo cho Python gửi thêm 256 mẫu loa (~191 lần/giây). Tốn **500 clock**.
3. **Telemetry 0 (`0x00..0x3F`, `00_xxxxxx`)**: 6 bit trạng thái nút/công tắc `{sw2, sw1, btnR, btnL, btnD, btnU}` (~10 lần/giây + ngay khi bấm nút). Tốn **500 clock**.
4. **Telemetry 1 (`0x60..0x6F`, `0110_xxxx`)**: 4 bit phần cứng `{mic_overflow, sw3, lcd_addr_3f, lcd_ok}` (~2 lần/giây + ngay khi LCD đổi trạng thái). Tốn **500 clock**.

**Hãy nhìn phép tính vàng (câu cực dễ ghi điểm khi giám khảo hỏi!):**
- Thời gian giữa 2 mẫu mic liên tiếp = **`2048` clock**.
- Gửi 1 gói mic 3 byte = **`1500` clock**.
- Thời gian rảnh còn dư giữa 2 gói mic = `2048 - 1500 =` **`548` clock**!
- 1 byte điều khiển (`Credit` hoặc `Telemetry`) tốn **`500` clock** (`< 548` clock, dư `48` clock an toàn!).
- Vì vậy, nếu ta **cấm không gửi quá 1 byte điều khiển trong mỗi chu kỳ 2048 clock** (nhờ cờ `ctrl_sent_this_frame`), thì tổng thời gian bận tối đa luôn là `1500 + 500 = 2000 < 2048` clock → **100% toán học không bao giờ mất mẫu mic!**

---

## 4. Mổ xẻ từng đoạn code trong `fpga/rtl/audio_uart_streamer.v`

### Phần 1: Gọi `uart_tx` & Mạch phân xử ưu tiên 4 cấp (Dòng 48–62)
```verilog
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk  (clk), .rst(rst),
        .data (tx_byte), .start(tx_start),
        .tx   (uart_txd), .busy(tx_busy)
    );

    wire can_issue   = ~tx_busy & ~tx_start;
    wire send_sample = can_issue &  sending;
    wire can_ctrl    = can_issue & ~sending & ~sample_valid & ~ctrl_sent_this_frame;
    wire send_credit = can_ctrl & (credit_pending != 8'd0);
    wire send_telem0 = can_ctrl & (credit_pending == 8'd0) & telem0_pending;
    wire send_telem1 = can_ctrl & (credit_pending == 8'd0) & ~telem0_pending & telem1_pending;
```
**Đọc từng sợi dây tổ hợp ở đây — cực kỳ logic và trong sáng:**
- **`can_issue = ~tx_busy & ~tx_start`**: Tại sao phải có thêm `& ~tx_start`?
  - Vì ở nhịp T khi ta gán `tx_start <= 1`, `uart_tx` mới nhận lệnh ở nhịp T+1 để kéo `tx_busy <= 1`! Nếu thiếu `~tx_start`, nhịp T+1 sẽ tưởng `tx_busy` vẫn bằng `0` và bắn đè thêm 1 byte nữa làm mất dữ liệu! Đây là mẫu **handshake 1-cycle guard** kinh điển trong thiết kế RTL!
- **Thứ tự ưu tiên từ cao xuống thấp:**
  1. **`send_sample` (Ưu tiên cao nhất):** Đang gửi dở gói mic 3 byte (`sending == 1`) → **bằng mọi giá phải gửi nốt cho xong cả 3 byte**, tuyệt đối không chèn bất kỳ byte điều khiển nào vào giữa 3 byte mic!
  2. **`can_ctrl`:** Chỉ mở cửa cho byte điều khiển khi: `uart_tx` rảnh (`can_issue`), không đang gửi mic (`~sending`), không vừa có mẫu mic mới đến (`~sample_valid`), và **chưa gửi byte điều khiển nào trong khung 2048 clock này** (`~ctrl_sent_this_frame`)!
  3. Trong nhóm điều khiển: **`send_credit` > `send_telem0` > `send_telem1`**. (Credit phát loa được ưu tiên cao hơn nút bấm/LCD để âm thanh không bao giờ bị khựng!)

### Phần 2: Chốt mẫu mic mới & Mở lại slot điều khiển (Dòng 90–100)
```verilog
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
```
- Mỗi khi `i2s_master` (Bài 09) báo `sample_valid = 1`:
  - Xóa `ctrl_sent_this_frame <= 1'b0` để cấp phép gửi tối đa 1 byte điều khiển ở khoảng trống sau gói mic mới này.
  - Nếu gói mic cũ chưa gửi xong (`sending == 1`) → dựng cờ `overflow <= 1'b1` (cờ báo lỗi giữ mãi đến khi reset).
  - Bình thường (`sending == 0`): chốt mẫu 24-bit vào `hold`, đặt `idx <= 0`, bật `sending <= 1`.

### Phần 3: Đóng gói & Bắn byte ra `uart_tx` (Dòng 103–133)
```verilog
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
            else if (send_credit) begin
                tx_byte              <= CREDIT_BYTE;           // 8'h4B
                tx_start             <= 1'b1;
                ctrl_sent_this_frame <= 1'b1;
            end
            else if (send_telem0) begin
                tx_byte              <= {2'b00, btn_sw_state}; // 0x00..0x3F
                tx_start             <= 1'b1;
                ctrl_sent_this_frame <= 1'b1;
                prev_btn_sw          <= btn_sw_state;
            end
            else if (send_telem1) begin
                tx_byte              <= {4'b0110, hw_status};  // 0x60..0x6F
                tx_start             <= 1'b1;
                ctrl_sent_this_frame <= 1'b1;
                prev_hw_stat         <= hw_status;
            end
```
- Lưu ý cấu trúc mã bit không bao giờ trùng lặp với Python `FpgaUartParser` (`fpga_link.py`):
  - Byte đầu mic: `1xxxxxxx` (`0x80..0xFF`)
  - Credit: `0100_1011` (`0x4B`)
  - Telemetry 0: `00xxxxxx` (`0x00..0x3F`)
  - Telemetry 1: `0110xxxx` (`0x60..0x6F`)
  - Bốn vùng mã hoàn toàn rời nhau, và bộ code demo gốc của phòng lab (`phat_mp3.py` / `song_cong.py`) chỉ bắt `0x4B` và bỏ qua mọi byte `0xxxxxxx` khác ở giữa gói → **tương thích ngược 100% với script của thầy!**

### Phần 4: Đếm Credit & Phát hiện thay đổi + Heartbeat (Dòng 136–151)
```verilog
            case ({credit_req, send_credit})
                2'b10: credit_pending <= credit_pending + 8'd1;
                2'b01: credit_pending <= credit_pending - 8'd1;
                default: ;
            endcase

            if ((btn_sw_state != prev_btn_sw) || hb0_tick)
                telem0_pending <= 1'b1;
            else if (send_telem0)
                telem0_pending <= 1'b0;
```
- Nhìn thấy quen không? `case ({credit_req, send_credit})` y hệt chiêu đếm `count` của Bài 07!
- Ngay khi bạn nhấn `BTNU`, `btn_sw_state != prev_btn_sw` bật `telem0_pending <= 1` ngay lập tức (độ trễ < 20 µs!). Còn khi không ai bấm gì, cứ mỗi `HB0_CLKS = 10_000_000` (100 ms), `hb0_tick` vẫn gửi lại trạng thái để trang Web luôn đồng bộ ngay khi bạn vừa mở trình duyệt!

---

## 5. Tự kiểm tra & Câu hỏi giám khảo
1. **Tại sao `ctrl_sent_this_frame` lại quan trọng đến vậy?**
   > *Trả lời:* Nếu không có cờ này, giả sử `credit` và `telem0` xảy ra liên tiếp nhau ngay trước mẫu mic kế tiếp, tổng thời gian truyền `1500 + 500 + 500 = 2500 > 2048` clock có thể làm trễ mẫu mic kế tiếp và gây `overflow`. Giới hạn tối đa 1 byte điều khiển mỗi khung đảm bảo `1500 + 500 = 2000 < 2048` clock tuyệt đối an toàn.
2. **Tại sao khi reset (`Dòng 76–77`), ta đặt sẵn `telem0_pending <= 1'b1; telem1_pending <= 1'b1;`?**
   > *Trả lời:* Để ngay khi FPGA vừa khởi động xong (chưa cần đợi 100 ms/500 ms hay đợi ai gạt công tắc), nó lập tức gửi trạng thái ban đầu của các công tắc `SW0..SW3` và `lcd_ok` lên cho server Python.

---

## Điều hướng Cây Brainstorm
- [← Bài 07: `audio_player.v`](07-audio-player.md) | [↑ Bản đồ Brainstorm](README.md) | **Hoàn tất Nhánh B!** Chuyển sang **Nhánh C (Âm thanh số I2S)**: [→ Bài 09: `i2s_master.v`](09-i2s-master.md)
