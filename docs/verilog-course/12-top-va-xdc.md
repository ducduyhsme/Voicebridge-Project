# ĐIỂM HỘI TỤ · Bài 12: `voicebridge_top.v` & `voicebridge_basys3.xdc` — Ghép Toàn Mạch & Gán Chân Basys 3

> **File mã nguồn:** [fpga/rtl/voicebridge_top.v](../../fpga/rtl/voicebridge_top.v) (254 dòng) & [fpga/constraints/voicebridge_basys3.xdc](../../fpga/constraints/voicebridge_basys3.xdc) (84 dòng)
> **Vị trí trên cây Brainstorm:** `Nhánh A (02–04)` + `Nhánh B (05–08)` + `Nhánh C (09)` + `Nhánh D (10–11)` ──▶ **`Bài 12 (Hội tụ Top + XDC)`** ──▶ `Bài 13 (5 Testbench)`

---

## 1. Ôn lại toàn bộ 4 nhánh hội tụ về đây!
Chúc mừng bạn đã đi hết 4 nhánh độc lập! Bây giờ bạn sẽ thấy `voicebridge_top.v` thực chất **không có thuật toán mới nào phức tạp cả** — nó giống như **tấm bo mạch chủ (mainboard)** cắm 11 con IC bạn vừa học xong lại với nhau bằng các sợi dây `wire`:
- **Nhánh A:** 8× `debounce` (Bài 02), 2× `vu_meter` (Bài 03), 1× `seven_seg_ctrl` (Bài 04).
- **Nhánh B:** 1× `audio_player` (Bài 05+06+07), 1× `audio_uart_streamer` (Bài 05+08).
- **Nhánh C:** 1× `i2s_master` (Bài 09).
- **Nhánh D:** 1× `lcd1602_i2c` (Bài 10+11).

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Kiến trúc phân cấp (Hierarchical Design) & Truyền tham số từ Top xuống các khối con** (để chạy thật ở 100 MHz, nhưng mô phỏng chỉ cần override tham số nhỏ gọn!).
2. **Cổng 2 chiều `inout wire` và đệm 3 trạng thái `IOBUF`** cho I2C (`assign lcd_scl = lcd_scl_oe ? 1'b0 : 1'bz;`).
3. **Đọc hiểu 100% file ràng buộc vật lý `.xdc`** (`PACKAGE_PIN`, `IOSTANDARD`, `create_clock`, `PULLDOWN`, `PULLUP`, `set_false_path`, cấu hình nén Bitstream SPIx4).

---

## 3. Bản đồ đấu dây bên trong `voicebridge_top.v`

```text
                    ┌─────────────────────────────────────────────────────┐
   btnC ──► 2-FF ──►│ rst                                                 │
   btnU/D/L/R ─────►│ 8x debounce (Bài 02) ──► btn_sw_state[5:0], sw3_db  │
   sw[3:0]    ─────►│                          mic_lr = sw0_db            │
                    └─────────────────────────────────────────────────────┘
                                         │
   INMP441 (JA3) ──► mic_sd ──► ┌────────────────┐ ──► left/right_data ──► MUX(sw0_db)
   MAX98357 (JA9) ◄── amp_din ◄─┤ i2s_master     │                            │
   SCK/WS (JA1,2,7,8) ◄─────────┤ (Bài 09)       │◄── play_sample             ├──► u_vu_mic ──► LED[6:0]
                                └───────┬────────┘        ▲                   │
                                        │ tx_req          │                   ▼
                                        ▼                 │        ┌──────────────────────┐
   Laptop RsRx (B18) ───────► ┌───────────────────────────┴──┐     │ audio_uart_streamer  │──► RsTx (A18)
                              │ audio_player (Bài 05+06+07)  │────►│ (Bài 05+08)          │
                              │  [uart_rx + demux + FIFO]    │credit└──────────────────────┘
                              └──┬──────────┬──────────┬─────┘                ▲
                                 │          │          │                      │ hw_status
                       lcd_wr/commit   host_state   lat_sec/csec              │
                                 ▼          │          │                      │
                          ┌──────────────┐  │          │                      │
   LCD JB1/JB2 (inout) ◄─►│ lcd1602_i2c  │──┼──────────┼──────────────────────┴──► LED[15] (lcd_ok)
                          │ (Bài 10+11)  │  │          │
                          └──────────────┘  ▼          ▼
                                         ┌────────────────┐
                                         │ seven_seg_ctrl │──► seg[6:0], dp, an[3:0]
                                         │ (Bài 04)       │
                                         └────────────────┘
```

---

## 4. Mổ xẻ từng khu vực trong `fpga/rtl/voicebridge_top.v`

### Khu vực 1: Bộ tham số Top-Level (Dòng 26–38)
- Toàn bộ thời gian thực tế 100 MHz (`DEBOUNCE_MAX = 1_000_000`, `HB0_CLKS = 10_000_000`, `I2C_QUARTER = 250`, `LCD_POWERUP = 5_000_000`...) đều được đặt ở đây làm mặc định cho tổng hợp bitstream thật.
- Khi mô phỏng trong `tb_voicebridge_top.v` (Bài 13), testbench chỉ cần truyền tham số nhỏ (`DEBOUNCE_MAX = 4`, `I2C_QUARTER = 4`, `LCD_POWERUP = 20`) → mô phỏng toàn hệ thống chạy xong trong vài trăm micro-giây!

### Khu vực 2: Đồng bộ Reset & 8 mạch chống rung (Dòng 74–95)
```verilog
    reg [1:0] rst_sync = 2'b11;
    always @(posedge clk) begin
        rst_sync <= {rst_sync[0], btnC};
    end
    wire rst = rst_sync[1];
```
- **Điểm tinh tế ở `= 2'b11;`:** Ngay khoảnh khắc chip FPGA vừa nạp bitstream xong (Power-On), `rst_sync` khởi đầu bằng `2'b11` → tạo ra **xung Reset tự động kéo dài 2 chu kỳ clock** để mọi module tự sạch sẽ mà bạn không cần phải bấm `BTNC`!
- Dòng 85–92: Gọi 8 bản sao `debounce` cho 4 nút và 4 công tắc.
- Dòng 94–95: `assign mic_lr = sw0_db;` và `assign amp_sd = ~rst;` (bật ampli MAX98357A suốt lúc chạy, chỉ tắt khi đang giữ Reset `BTNC`).

### Khu vực 3: Ghép I2S chung cho cả Mic lẫn Loa (Dòng 98–127)
```verilog
        .tx_left    (play_sample),
        .tx_right   (play_sample),
```
- Vì âm thanh giọng nói TTS từ Python là Mono, ta đưa cùng 1 `play_sample` vào cả `tx_left` lẫn `tx_right` — nên dù chân `SD` của MAX98357A chọn kênh Trái, Phải hay `(L+R)/2`, loa vẫn phát to và đúng 100%!
- Dòng 123–127: Chia chung `i2s_sck` cho cả `mic_sck (JA1)` lẫn `amp_bclk (JA7)`, và chung `i2s_ws` cho cả `mic_ws (JA2)` lẫn `amp_lrc (JA8)`.

### Khu vực 4: Đệm 3 trạng thái Open-Drain cho LCD1602 (`inout`) (Dòng 172–176)
```verilog
    assign lcd_scl = lcd_scl_oe ? 1'b0 : 1'bz;
    assign lcd_sda = lcd_sda_oe ? 1'b0 : 1'bz;
```
- Đây chính là cầu nối biến tín hiệu `lcd_scl_oe`/`lcd_sda_oe` từ `i2c_master` (Bài 10) thành **chân vật lý 2 chiều `IOBUF` / `OBUFT`** trên FPGA Artix-7!
  - `lcd_sda` vừa được lái (`0` hoặc `1'bz`), vừa được đưa ngược vào `.sda_in(lcd_sda)` (`Dòng 197`) để `i2c_master` đọc phản hồi `ACK` từ chip PCF8574!
  - Nếu xem báo cáo tổng hợp Vivado của dự án này, bạn sẽ thấy đúng dòng `IOBUF: 1` (cho `lcd_sda` 2 chiều) và `OBUFT: 1` (cho `lcd_scl` 1 chiều open-drain)!

### Khu vực 5: Chọn kênh Mic, Đóng gói Telemetry & Xuất LED (Dòng 200–252)
```verilog
    wire signed [23:0] mic_sample = sw0_db ? right_data  : left_data;
    wire               mic_valid  = sw0_db ? right_valid : left_valid;

    wire [5:0] btn_sw_state = {sw2_db, sw1_db, btnR_db, btnL_db, btnD_db, btnU_db};
    wire [3:0] hw_status    = {mic_overflow, sw3_db, lcd_addr_3f, lcd_ok};
```
- Thứ tự từng bit trong `btn_sw_state` và `hw_status` khớp chính xác từng bit với hàm `_apply_telem0` và `_apply_telem1` bên Python (`voicebridge/fpga_link.py`)!
- Dòng 251–252:
  - `assign led[7] = (host_state == 3'd1) | btnU_db;` → Đèn `LED7` sáng khi đang ở trạng thái Listening (dù kích bằng Auto-VAD từ Python hay bằng nhấn giữ `BTNU` trên bo!).
  - `assign led[15] = lcd_ok;` → Đèn `LED15` sáng liên tục ngay khi LCD1602 nhận ACK trên I2C!

---

## 5. Đọc hiểu 100% file Constraint `fpga/constraints/voicebridge_basys3.xdc` (84 dòng)

Nếu Verilog là **bản vẽ mạch điện**, thì file `.xdc` (Xilinx Design Constraints) là **bản đồ nối dây từ tên cổng Verilog ra đúng chân đồng hàn trên bo Basys 3**!

1. **Khai báo Clock 100 MHz (`Dòng 7–8`):**
   ```tcl
   set_property -dict { PACKAGE_PIN W5   IOSTANDARD LVCMOS33 } [get_ports clk]
   create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports clk]
   ```
   - `PACKAGE_PIN W5`: nối cổng `clk` với chân `W5` của chip `xc7a35tcpg236-1`.
   - `IOSTANDARD LVCMOS33`: chuẩn điện áp logic CMOS 3.3V.
   - `create_clock -period 10.00`: báo cho Vivado biết clock chạy chu kỳ `10.00 ns` (`100 MHz`) để Vivado tính toán Timing (`WNS = +0.579 ns > 0` nghĩa là mạch chạy kịp 100 MHz với biên dư an toàn `0.579 ns`!).
2. **Điện trở kéo nội `PULLDOWN TRUE` & `PULLUP TRUE`:**
   - `mic_sd` (`J2`, `Dòng 26`): bật **`PULLDOWN TRUE`** vì micro INMP441 thả nổi chân `SD` ở khe bit 25..31 và khi chưa cắm mic; kéo xuống nội giữ mức `0` sạch sẽ, tránh nhiễu.
   - `lcd_scl` (`A14`) & `lcd_sda` (`A16`, `Dòng 36–37`): bật **`PULLUP TRUE`** làm lớp dự phòng kéo lên 3.3V ngay cả khi chưa cắm module LCD vào Pmod JB, đảm bảo bus không trôi nổi.
3. **`set_false_path` cho các cổng I/O chậm bất đồng bộ (`Dòng 76–77`):**
   ```tcl
   set_false_path -from [get_ports {btnC btnU ... RsRx}]
   set_false_path -to   [get_ports {mic_sck ... led[*] seg[*] ...}]
   ```
   - Các tín hiệu nút bấm, LED, UART 2 Mbaud, I2S 3.125 MHz, I2C 100 kHz đều chậm hơn rất nhiều so với 100 MHz và đã được đồng bộ 2-FF / lấy mẫu giữa bit, nên ta báo Vivado bỏ qua kiểm tra trễ ngoại vi giữa chân chip và bên ngoài (chỉ siết chặt Timing bên trong chip!).
4. **Cấu hình Bitstream & Bộ nhớ Flash (`Dòng 80–84`):**
   - `CFGBVS VCCO` + `CONFIG_VOLTAGE 3.3`: khai báo điện áp bank cấu hình Basys 3 là 3.3V (thiếu 2 dòng này Vivado báo lỗi DRC khi xuất bitstream!).
   - `BITSTREAM.GENERAL.COMPRESS TRUE`: nén file `.bit` từ ~2.1 MB xuống còn **683 KB**, nạp JTAG nhanh gấp 3 lần!
   - `CONFIG_MODE SPIx4` + `CONFIGRATE 33`: chuẩn sẵn cho việc ghi vào bộ nhớ QSPI Flash của Basys 3 nếu muốn bật điện là chạy luôn không cần nạp lại.

---

## 6. Tự kiểm tra & Câu hỏi giám khảo
1. **Con số `WNS = +0.579 ns` khi build Vivado có ý nghĩa gì?**
   > *Trả lời:* WNS (Worst Negative Slack) là độ dư thời gian của đường tín hiệu chậm nhất trong toàn mạch so với chu kỳ clock 10 ns (100 MHz). Dương (`+0.579 ns`) nghĩa là mọi đường tín hiệu đều kịp hoàn thành trước sườn lên clock kế tiếp, đạt 100% yêu cầu Timing.
2. **Vì sao `lcd_sda` trong báo cáo Vivado tổng hợp thành `IOBUF` mà `mic_sd` lại thành `IBUF`?**
   > *Trả lời:* `mic_sd` chỉ đọc một chiều (`input`), còn `lcd_sda` là cổng hai chiều `inout` vừa xuất mức thấp open-drain (`lcd_sda_oe ? 1'b0 : 1'bz`) vừa đọc mức điện áp ngược vào `.sda_in(lcd_sda)` để kiểm tra bit ACK.

---

## Điều hướng Cây Brainstorm
- [← Bài 11: `lcd1602_i2c.v`](11-lcd1602-i2c.md) | [↑ Bản đồ Brainstorm](README.md) | **Bài cuối cùng — Kiểm chứng toàn hệ thống bằng Mô phỏng:** [→ Bài 13: 5 file Testbench (`fpga/sim/tb_*.v`)](13-testbench.md)
