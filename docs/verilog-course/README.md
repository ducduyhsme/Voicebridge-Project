# Khóa học Verilog từ Con Số 0 — Giải mã 100% mã nguồn FPGA VoiceBridge 2026

> Dành cho người **chưa biết gì về Verilog**. Học theo **cây Brainstorm**: bắt đầu từ **Bài 01 (Gốc rễ)**, sau đó rẽ sang từng nhánh từ dễ đến khó. Mỗi bài đều có mục **"Ôn lại kiến thức cũ dùng trong bài này"** gắn trực tiếp với bài cha của nó để bạn học mới mà không bao giờ quên cũ.
>
> **Mẹo trực quan:** Mở file [VERILOG_BRAINSTORM_MAP.html](../VERILOG_BRAINSTORM_MAP.html) trực tiếp bằng trình duyệt Chrome/Edge để xem **sơ đồ cây Brainstorm tương tác** (bấm vào từng ô để thấy đường liên kết kiến thức từ gốc rễ và tích đánh dấu bài đã học xong!).

---

## Bản đồ Cây Brainstorm Toàn Khóa Học

```mermaid
flowchart TD
    B01["GỐC RỄ · Bài 01\nTư duy phần cứng & 10 nền tảng Verilog\n(module, wire/reg, clock, <= vs =)"]

    B01 --> A1["Nhánh A · Bài 02\ndebounce.v\n(Đồng bộ 2-FF & chống rung nút)"]
    A1 --> A2["Nhánh A · Bài 03\nvu_meter.v\n(Số bù 2, dịch bit >>, generate for)"]
    A2 --> A3["Nhánh A · Bài 04\nseven_seg_ctrl.v\n(always @*, function, quét 4 LED 7 đoạn)"]

    B01 --> B1["Nhánh B · Bài 05\nuart_tx.v & uart_rx.v\n(Truyền nối tiếp 2 Mbaud, Shift Reg, FSM)"]
    B1 --> B2["Nhánh B · Bài 06\nuart_rx_demux.v\n(FSM 7 trạng thái, gói tin tự đồng bộ bit 7)"]
    B2 --> B3["Nhánh B · Bài 07\naudio_player.v\n(FIFO vòng 8192 mẫu BRAM & Credit)"]
    B1 --> B4["Nhánh B · Bài 08\naudio_uart_streamer.v\n(Arbiter ưu tiên 4 mức & Telemetry)"]
    B3 --> B4

    B01 --> C1["Nhánh C · Bài 09\ni2s_master.v\n(Chia xung 3.125 MHz, Philips I2S song công)"]

    B01 --> D1["Nhánh D · Bài 10\ni2c_master.v\n(Open-Drain 1'bz, I2C 100 kHz, cứu bus 9 SCL)"]
    D1 --> D2["Nhánh D · Bài 11\nlcd1602_i2c.v\n(Tự dò 0x27→0x3F, Double-Buffer, task HD44780)"]

    A3 --> E1
    B3 --> E1
    B4 --> E1
    C1 --> E1
    D2 --> E1

    E1["HỘI TỤ · Bài 12\nvoicebridge_top.v & voicebridge_basys3.xdc\n(Đấu nối toàn bộ 11 module & gán chân Basys 3)"]
    E1 --> E2["KIỂM CHỨNG · Bài 13\n5 file Testbench (fpga/sim/tb_*.v)\n(Mô phỏng xác minh không cần mạch thật)"]
```

---

## Mục lục chi tiết từng nhánh & thứ tự học khuyên dùng

Nếu bạn mới tinh, hãy đi đúng theo số thứ tự từ **Bài 01 → Bài 13**. Mỗi bài chỉ tốn khoảng 10–20 phút đọc nhưng bạn sẽ hiểu **từng dòng code** của toàn bộ 17 file `.v` + 1 file `.xdc` trong dự án:

| Thứ tự | Nhánh | Bài học | File giải mã | Kế thừa từ bài | Kiến thức mới trọng tâm |
|---|---|---|---|---|---|
| 01 | **Gốc rễ** | [Bài 01: Gốc rễ Verilog](01-goc-re-verilog.md) | Nền tảng chung | *(Bắt đầu từ đây)* | Phần cứng song song, `module`, `wire`/`reg`, bit-vector, `assign`, `always @(posedge clk)`, `<=` vs `=`, `parameter` |
| 02 | **Nhánh A** (Giao diện bo) | [Bài 02: Chống rung nút bấm](02-debounce.md) | `fpga/rtl/debounce.v` | Bài 01 | Đồng bộ 2 Flip-Flop chống metastability, bộ đếm thời gian, `$clog2`, phép ghép bit `{a, b}` |
| 03 | **Nhánh A** (Giao diện bo) | [Bài 03: Thanh LED đo âm lượng](03-vu-meter.md) | `fpga/rtl/vu_meter.v` | Bài 01, 02 | Số có dấu bù 2 (2's complement), trị tuyệt đối phần cứng, dịch bit `>>`, toán tử OR thu gọn `\|`, `generate for` |
| 04 | **Nhánh A** (Giao diện bo) | [Bài 04: Điều khiển LED 7 đoạn](04-seven-seg-ctrl.md) | `fpga/rtl/seven_seg_ctrl.v` | Bài 01, 02, 03 | Mạch tổ hợp `always @(*)`, `function`, đổi nhị phân sang BCD không cần phép chia, quét thời gian active-low |
| 05 | **Nhánh B** (Giao tiếp PC) | [Bài 05: Bộ phát & nhận UART](05-uart-tx-rx.md) | `uart_tx.v`, `uart_rx.v` | Bài 01, 02 | Khung UART 8N1 2 Mbaud, thanh ghi dịch (shift register), máy trạng thái FSM 4 bước, lấy mẫu giữa bit |
| 06 | **Nhánh B** (Giao tiếp PC) | [Bài 06: Bộ tách gói tin UART](06-uart-rx-demux.md) | `fpga/rtl/uart_rx_demux.v` | Bài 01, 05 | FSM 7 trạng thái, giao thức tự đồng bộ `bit[7]=1`, tách 4 loại dữ liệu (Audio, LCD, Status, Latency) |
| 07 | **Nhánh B** (Giao tiếp PC) | [Bài 07: Bộ đệm phát loa FIFO](07-audio-player.md) | `fpga/rtl/audio_player.v` | Bài 05, 06 | Gọi module con (Instantiation), bộ nhớ vòng FIFO trên Block RAM 8192 mẫu, độ trễ đọc 1 chu kỳ, cơ chế Credit |
| 08 | **Nhánh B** (Giao tiếp PC) | [Bài 08: Bộ gửi Mic + Telemetry](08-audio-uart-streamer.md) | `fpga/rtl/audio_uart_streamer.v` | Bài 05, 07 | Bộ phân xử ưu tiên (Arbiter) 4 cấp, giới hạn băng thông toán học 2000 < 2048 clk, Heartbeat timer |
| 09 | **Nhánh C** (Âm thanh số) | [Bài 09: Giao tiếp âm thanh I2S](09-i2s-master.md) | `fpga/rtl/i2s_master.v` | Bài 01, 02, 05 | Chia xung SCK 3.125 MHz, chuẩn Philips I2S 64 bit (trễ MSB 1 nhịp), thu Mic & phát Loa song công |
| 10 | **Nhánh D** (Màn hình LCD) | [Bài 10: Giao tiếp I2C Open-Drain](10-i2c-master.md) | `fpga/rtl/i2c_master.v` | Bài 01, 02, 05 | Cực máng hở Open-Drain (`1'bz`), FSM 4 pha/bit (100 kHz), START/STOP/ACK/NACK, cứu bus 9 xung SCL |
| 11 | **Nhánh D** (Màn hình LCD) | [Bài 11: Điều khiển LCD1602 I2C](11-lcd1602-i2c.md) | `fpga/rtl/lcd1602_i2c.v` | Bài 06, 07, 10 | Tự dò địa chỉ `0x27 → 0x3F`, Double-Buffer 32 byte chống nhấp nháy, `task` Verilog, nạp lệnh HD44780 4-bit |
| 12 | **Hội tụ** | [Bài 12: Ghép toàn mạch & Gán chân](12-top-va-xdc.md) | `voicebridge_top.v`, `voicebridge_basys3.xdc` | Tất cả 02–11 | Kiến trúc Top-Level nối dây 11 khối con, cổng hai chiều `inout` + `IOBUF`, đọc hiểu toàn bộ file XDC |
| 13 | **Kiểm chứng** | [Bài 13: Hiểu 5 file Testbench](13-testbench.md) | `fpga/sim/tb_*.v` | Bài 12 | Tư duy mô phỏng, `` `timescale ``, `initial`, `#delay`, `wait`, `tri1`, giả lập Mic/UART/I2C Slave tự chấm PASS/FAIL |

---

## Cách học hiệu quả nhất để thi & trả lời Giám khảo
1. **Đừng học thuộc lòng code** — hãy học **câu chuyện tín hiệu đi từ đâu tới đâu**: mỗi bài đều có sơ đồ luồng dữ liệu + ví dụ chạy tay từng chu kỳ clock.
2. **Đọc song song với code thật:** Mở bài học ở một bên, mở file `.v` tương ứng ở bên kia; mọi giải thích đều ghi rõ đúng số dòng (`Dòng X–Y`).
3. **Tự kiểm tra cuối mỗi bài:** Trả lời 2–3 câu hỏi cuối bài trước khi sang ô tiếp theo trên cây Brainstorm — đây cũng chính là các câu giám khảo Vòng 1 hay hỏi nhất.
