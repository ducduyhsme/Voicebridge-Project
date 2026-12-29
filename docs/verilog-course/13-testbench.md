# KIỂM CHỨNG · Bài 13: Giải mã 5 File Testbench (`fpga/sim/tb_*.v`) — Mô phỏng Trước Khi Nạp Mạch

> **5 File mã nguồn:**
> - [tb_i2s_master.v](../../fpga/sim/tb_i2s_master.v) (92 dòng)
> - [tb_audio_player.v](../../fpga/sim/tb_audio_player.v) (163 dòng)
> - [tb_audio_uart_streamer.v](../../fpga/sim/tb_audio_uart_streamer.v) (123 dòng)
> - [tb_lcd1602_i2c.v](../../fpga/sim/tb_lcd1602_i2c.v) (232 dòng)
> - [tb_voicebridge_top.v](../../fpga/sim/tb_voicebridge_top.v) (132 dòng)
>
> **Vị trí trên cây Brainstorm:** `Bài 12 (voicebridge_top.v)` ──▶ **`Bài 13 (5 file Testbench)`** *(Đích đến cuối khóa!)*

---

## 1. Ôn lại kiến thức cũ (liên kết toàn bộ Bài 01–12)
Mọi module bạn đã học từ Bài 02 đến Bài 12 đều là **mã tổng hợp được (Synthesizable RTL)** — nghĩa là Vivado đúc chúng thành mạch điện thật trên FPGA.
Riêng 5 file `tb_*.v` nằm trong `fpga/sim/` là **Testbench (Mạch thử ảo)** — chúng **KHÔNG nạp lên FPGA**, mà chỉ chạy trên phần mềm **Vivado Simulator (`xsim`)** trên máy tính để **tự tạo tín hiệu giả, tự so sánh kết quả và tự in ra `PASS` hoặc `FAIL`**!

## 2. Kiến thức mới riêng của Testbench (chỉ dùng khi mô phỏng!)
| Cú pháp Testbench | Ý nghĩa | Ví dụ thật trong dự án |
|---|---|---|
| `` `timescale 1ns / 1ps `` | Đơn vị thời gian `#1` = `1 ns`, độ phân giải `1 ps` | Dòng đầu mọi file `tb_*.v` |
| `always #5 clk = ~clk;` | Đảo `clk` mỗi `5 ns` → chu kỳ `10 ns` = **clock ảo 100 MHz**! | Tạo nhịp tim 100 MHz không cần thạch anh |
| `initial begin ... end` | Chạy kịch bản thử nghiệm tuần tự 1 lần duy nhất từ lúc `t = 0` | Nhả reset, bắn gói UART, kiểm tra kết quả |
| `#200`, `#(BIT_NS)` | Đợi trôi qua `200 ns` hay `500 ns` | Giả lập tốc độ 2 Mbaud (`500 ns`/bit) |
| `wait (dieu_kien);` | Tạm dừng kịch bản đợi đến khi tín hiệu đạt điều kiện | `wait (led[15] == 1'b1);` (đợi LCD OK) |
| `repeat (100) @(posedge clk);` | Đợi đúng `100` sườn lên clock | Căn nhịp chính xác 2048 clock/mẫu mic |
| `!==` và `===` | So sánh **4 giá trị** (`0, 1, X, Z`) — bắt được cả lỗi chưa khởi tạo `X`! | `if (got !== S0)` |
| `tri1 scl; tri1 sda;` | Mô phỏng sợi dây có **điện trở kéo lên 3.3V** (`1'bz` tự thành `1`) | Dùng cho bus I2C Open-Drain ở `tb_lcd1602_i2c` |
| `$display(...)` & `$finish;` | In kết quả ra màn hình console và kết thúc mô phỏng | `$display("PASS: ..."); $finish;` |

---

## 3. Mổ xẻ từng Testbench trong dự án

### Testbench 1: `tb_i2s_master.v` — Kiểm tra thu & phát I2S bằng vòng lặp Loopback
- **Liên kết:** Kiểm chứng **Bài 09 (`i2s_master.v`)**.
- **Chiêu kiểm thử thông minh (2 chiều cùng lúc):**
  1. **Chiều thu (Mic ảo — `Dòng 43–51`):** Viết một mô hình micro INMP441 giả chạy theo `sck` và `ws`: mỗi khi `ws` đổi, đặt `k = 0` rồi đẩy từng bit `L_VAL = 24'h123456` (kênh Trái) và `R_VAL = 24'hABCDEF` (kênh Phải) ra dây `sd` sau độ trễ `#5 ns`. Khối kiểm tra xác nhận `dut` giải mã ra đúng từng bit `left_data === L_VAL` và `right_data === R_VAL`!
  2. **Chiều phát (Loopback — `Dòng 32–41`):** Đặt một con `i2s_master` thứ hai (`loopback`) và nối dây **`dout` của `dut` thẳng vào chân `i2s_sd` của `loopback`**! Nếu `loopback` đọc lại được chính xác `TX_L = 24'h654321` và `TX_R = 24'h8F0E1D`, chứng tỏ định dạng Philips I2S phát ra MAX98357A chuẩn 100%!
- **Kết quả:** Đợi đủ 6 khung cả 4 kênh → `errors == 0` → in **`PASS: tb_i2s_master thu va phat I2S deu dung`**.

---

### Testbench 2: `tb_audio_player.v` — Thử lửa toàn bộ chiều Laptop → FPGA
- **Liên kết:** Kiểm chứng **Bài 05 (`uart_rx.v`) + Bài 06 (`uart_rx_demux.v`) + Bài 07 (`audio_player.v`)**.
- **Cấu hình rút gọn cho mô phỏng nhanh (`Dòng 30`):** `ADDR_W = 4` (FIFO 16 mẫu) và `CREDIT_SHIFT = 1` (phát 1 credit sau mỗi **2 mẫu** thay vì 256 mẫu).
- **3 `task` mô phỏng (`Dòng 43–68`):**
  - `uart_send(b)`: Tạo đúng khung UART 8N1 (`rxd=0` 500ns → 8 bit LSB-first → `rxd=1` 500ns).
  - `send_sample(s)`: Đóng gói mẫu 24-bit thành 3 byte `{1, s[23:17]}`, `{0, s[16:10]}`, `{0, s[9:3]}`.
  - `pull(got)`: Giả lập `i2s_master` nháy `play_req = 1`, đợi `play_valid`, đọc về `play_sample`.
- **5 bài test khắc nghiệt chạy liên hoàn (`Dòng 89–158`):**
  1. Gửi `0x7F` (Flush), xen lẫn **byte đầu mồ côi `0x85`** và **byte rác đơn lẻ `0x33`** giữa 4 mẫu `S0..S3` → kiểm tra đọc ra đủ đúng `S0, S1, S2, S3`, mẫu thứ 5 ra `24'd0` và `fifo_empty == 1`.
  2. Gửi `0x7E` + 32 ký tự `"VoiceBridge TestHello Judge 2026"` → kiểm tra `commits == 1` và khớp đủ 32 ký tự.
  3. Gửi `0x7C, 0x1B` → kiểm tra `host_state == 3`, `host_vad_active == 1`, `host_dir_en2vi == 1`.
  4. Gửi `0x7B, 2, 45` → kiểm tra `lat_valid == 1`, `lat_sec == 2`, `lat_csec == 45`.
  5. **Test "cắt ngang":** Gửi dở gói LCD (`0x7E, "A", "B"`) rồi bất ngờ bắn mẫu âm thanh `S4` (`bit 7 = 1`) → xác nhận `commits` vẫn bằng `1` (không bị commit lỗi) và `pull(got)` lấy ra đúng `S4`!
  6. Kiểm tra tổng `credits == 2` và `overflow == 0` → **`PASS`**.

---

### Testbench 3: `tb_audio_uart_streamer.v` — Thử tải chiều FPGA → Laptop
- **Liên kết:** Kiểm chứng **Bài 05 (`uart_tx.v`) + Bài 08 (`audio_uart_streamer.v`)**.
- **Kịch bản (`Dòng 40–58`):**
  - Dùng hàm tạo mẫu giả ngẫu nhiên `pattern(n) = (n * 24'h01F3A7) ^ 24'hA5A5A5` bắn liên tục `40` mẫu đúng nhịp `2048` clock/mẫu.
  - Cố tình bắn `credit_req` **dày gấp 85 lần thực tế** (cứ 3 mẫu 1 credit thay vì 256 mẫu!) và đổi `btn_sw_state` ở mẫu 12, đổi `hw_status` ở mẫu 20!
- **Bộ giải mã UART phần mềm (`Dòng 66–99`):** Bắt sườn xuống `@(negedge txd)`, dịch `BIT_NS/2` vào giữa bit (giống hệt `uart_rx.v` ở Bài 05!), kiểm tra Stop bit == `1`, tách mẫu 21-bit so sánh với `pattern(n_rx)[23:3]`, đếm `0x4B`, `telem0` (`0x00..0x3F`), `telem1` (`0x60..0x6F`).
- **Xác nhận:** Đủ `40/40` mẫu không sai 1 bit, đủ 100% credit, bắt đúng `last_btn == 6'b101010` và `last_hw == 4'b0111`, và **`overflow == 0`** → **`PASS`**.

---

### Testbench 4: `tb_lcd1602_i2c.v` — Giả lập cả chip PCF8574 lẫn màn hình HD44780!
- **Liên kết:** Kiểm chứng **Bài 10 (`i2c_master.v`) + Bài 11 (`lcd1602_i2c.v`)**.
- **Chi tiết cực đỉnh (`Dòng 22–28`):**
  ```verilog
  tri1 scl;
  tri1 sda;
  assign scl = scl_oe ? 1'b0 : 1'bz;
  assign sda = sda_oe ? 1'b0 : 1'bz;
  assign sda = slave_sda_low ? 1'b0 : 1'bz;
  ```
  - Dùng `tri1` để mô phỏng điện trở pull-up thật trên breadboard: khi cả Master lẫn Slave thả `1'bz`, dây tự lên `1`; khi 1 trong 2 kéo `0`, dây xuống `0`!
- **Mô hình Slave ảo (`Dòng 62–135`):**
  - Bắt điều kiện `START` (`negedge sda` khi `scl === 1`) và `STOP` (`posedge sda` khi `scl === 1`).
  - Tự kéo `slave_sda_low = 1` ở nhịp ACK thứ 9 **chỉ khi địa chỉ khớp với `active_addr`**.
  - Hàm `process_pcf8574`: theo dõi **sườn xuống của bit `EN` (`p[2]`)**, tự ghép lại 2 nibble cao + thấp thành byte 8-bit HD44780, ghi nhận các lệnh khởi tạo (`0x28`, `0x01`, `0x0C`, `0x80`, `0xC0`) và ghi từng ký tự vào mảng `ddram[0:31]`!
- **2 kịch bản kiểm chứng (`Dòng 168–228`):**
  - **Case A (`active_addr = 7'h27`):** Kiểm tra `lcd_ok == 1`, `lcd_addr_3f == 0`, đã nhận đủ 3 lệnh init, `ddram` khớp y nguyên `"VoiceBridge 2026Ready - Basys 3 "`, sau đó ghi động `"Hello Judge!    VoiceBridge OK  "` và kiểm tra lại đủ 32 ký tự!
  - **Case B (`active_addr = 7'h3F`):** Reset lại với Slave chuyển sang `0x3F` (tức `0x27` sẽ bị NACK!) → kiểm tra tự động fallback **`lcd_addr_3f == 1`** và vẽ lại đúng 32 ký tự boot → **`PASS`**!

---

### Testbench 5: `tb_voicebridge_top.v` — Kiểm tra Tích hợp Toàn Hệ Thống
- **Liên kết:** Kiểm chứng **Bài 12 (`voicebridge_top.v`)** (gắn tất cả 11 module con cùng lúc!).
- Khởi tạo `voicebridge_top` với bộ tham số mô phỏng nhanh (`DEBOUNCE_MAX=4`, `I2C_QUARTER=4`, `LCD_POWERUP=20`...), nối với I2C Slave ảo ở `0x27`, rồi tự động kiểm tra:
  1. Đợi `LED15` (`led[15]`) bật sáng (`lcd_ok == 1`).
  2. Gửi UART `0x7C, 0x09` (trạng thái `Listening`) → kiểm tra `LED7` bật sáng.
  3. Nhấn nút ảo `btnU = 1` → kiểm tra FPGA tự gửi đúng gói telemetry `btnU` và `lcd_ok` ra chân `RsTx`.
  4. Gửi độ trễ `1.42` giây (`0x7B, 1, 42`), kiểm tra `amp_sd == 1` và LED 7 đoạn đang quét (`an !== 4'b1111`) → **`PASS`**!

---

## 4. Cách tự chạy lại cả 5 Testbench trên máy của bạn
Chỉ cần chạy 1 lệnh PowerShell duy nhất (đã viết sẵn trong [fpga/tcl/run_sims.ps1](../../fpga/tcl/run_sims.ps1)):
```powershell
powershell -ExecutionPolicy Bypass -File "fpga\tcl\run_sims.ps1"
```
Script sẽ tự gọi `xvlog.bat` (biên dịch cú pháp) → `xelab.bat -mt off` (ghép module) → `xsim.bat -R` (chạy mô phỏng) cho cả 5 testbench và in `PASS` cho từng bài!

---

## Tổng kết Chúc mừng Hoàn Thành Khóa Học!
Bạn vừa đi trọn **13 bài học — 100% mã nguồn của toàn bộ 17 file `.v` + 1 file `.xdc`** trong dự án VoiceBridge 2026:
- Bạn biết tư duy phần cứng song song, `wire/reg`, `<=` vs `=` (**Bài 01**).
- Bạn hiểu trọn Nhánh giao diện bo mạch (`debounce`, `vu_meter`, `seven_seg_ctrl` — **Bài 02–04**).
- Bạn hiểu trọn Nhánh truyền thông PC ↔ FPGA (`uart_tx/rx`, `uart_rx_demux`, `audio_player` FIFO BRAM + Credit, `audio_uart_streamer` Arbiter — **Bài 05–08**).
- Bạn hiểu trọn Nhánh âm thanh số I2S song công (`i2s_master` — **Bài 09**).
- Bạn hiểu trọn Nhánh LCD1602 I2C Open-Drain & Double-Buffer (`i2c_master`, `lcd1602_i2c` — **Bài 10–11**).
- Bạn hiểu cách ghép toàn hệ thống, gán chân Basys 3 và viết Testbench chứng minh mạch đúng (**Bài 12–13**).

---

## Điều hướng Cây Brainstorm
- [← Bài 12: `voicebridge_top.v` & `voicebridge_basys3.xdc`](12-top-va-xdc.md) | [↑ Quay về Bản đồ Brainstorm](README.md) | [🗺️ Mở Bản đồ Brainstorm Tương Tác](../VERILOG_BRAINSTORM_MAP.html)
