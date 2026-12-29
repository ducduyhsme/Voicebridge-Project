# VoiceBridge Chip Challenge 2026 — Vòng 1 (Việt → Anh trên FPGA Basys 3)

Hệ thống dịch giọng nói **Việt → Anh** thời gian thực sử dụng **Digilent Basys 3 (Artix-7 `xc7a35tcpg236-1`)**, micro I2S **INMP441**, ampli I2S **MAX98357A** + loa 8 Ω, màn hình **LCD1602 3.3V (I2C PCF8574)** và server Python (**FastAPI + WebSocket**).

```text
INMP441 (I2S Mic) → Basys 3 (I2S Master 48.828 kHz) → USB-UART 2 Mbaud
→ Python Server (VAD + Lọc nhiễu STFT + STT + Argos/MyMemory + SAPI5/Google/Fish Audio TTS)
→ Basys 3 (BRAM FIFO + LCD1602 I2C + LED 7 đoạn) → MAX98357A (Loa 8 Ω) + LCD1602
```

## Hướng dẫn từ đầu đến đít để lắp mạch hoàn thiện sản phẩm

Toàn bộ chân cắm dưới đây khớp 100% với [voicebridge_basys3.xdc](fpga/constraints/voicebridge_basys3.xdc) và bitstream [voicebridge_top.bit](bitstream/voicebridge_top.bit). Bro có thể mở thêm sơ đồ đấu dây tương tác offline tại [docs/SO_DO_DAU_DAY.html](docs/SO_DO_DAU_DAY.html).

### Bước 1: Chuẩn bị linh kiện & dụng cụ
- **Kit FPGA Digilent Basys 3** + cáp micro-USB (cáp truyền dữ liệu, không dùng cáp chỉ sạc).
- **Micro I2S INMP441** (đã hàn chân header).
- **Mạch khuếch đại I2S MAX98357A** + **Loa 8 Ω** (4–8 Ω, ≤ 3 W).
- **Màn hình LCD1602 bản 3.3V** đã gắn sẵn **module I2C PCF8574** phía sau.
- **Nguồn 1 chiều 5V rời** (nguồn lab hoặc nguồn USB 5V ≥ 1A tách dây `+5V` và `GND`).
- **Breadboard** + dây cắm đực–cái, đực–đực (nên chia màu: Đỏ = `5V`, Cam/Vàng = `3.3V`, Đen = `GND`, màu khác = tín hiệu) + tua-vít nhỏ (để chỉnh tương phản LCD).

> **Quy tắc an toàn bắt buộc trước khi cắm dây:** Tắt công tắc nguồn trên Basys 3, rút cáp USB và tắt nguồn 5V rời. Tuyệt đối **không** để đường `5V` chạm vào bất kỳ chân Pmod nào của Basys 3, không cấp `5V` cho INMP441 hay LCD 3.3V.

### Bước 2: Cách đọc đúng thứ tự chân cổng Pmod trên Basys 3
Đặt mạch Basys 3 nằm ngửa (mặt linh kiện hướng lên), nhìn thẳng vào lỗ cắm Pmod (`JA` ở mép trái trên, `JB` ở mép phải trên):
- **Hàng trên (6 lỗ):** `1 – 2 – 3 – 4 – GND (5) – VCC 3.3V (6)`
- **Hàng dưới (6 lỗ):** `7 – 8 – 9 – 10 – GND (11) – VCC 3.3V (12)`
- Luôn đối chiếu lại ký hiệu số `1`, `7`, `GND`, `VCC` in trắng ngay sát cổng trên bo mạch trước khi cắm.

### Bước 3: Lập thanh Mass chung (Common GND) trên Breadboard
1. Chọn một đường rail màu xanh (`-`) trên breadboard làm **GND chung**.
2. Nối **GND của nguồn 5V rời** vào thanh GND chung này.
3. Chọn một hàng riêng biệt (hoặc rail đỏ `+` riêng) cho **+5V rời** — chỉ dùng duy nhất cho chân `VIN` của MAX98357A.

### Bước 4: Đấu dây Micro INMP441 → Pmod JA (hàng trên)
| Chân INMP441 | Cắm vào Pmod JA | Chân FPGA | Lưu ý |
|---|---|---|---|
| `SCK` | `JA1` | `J1` | Xung clock I2S 3.125 MHz |
| `WS` | `JA2` | `L2` | Xung chọn kênh 48.828 kHz |
| `SD` | `JA3` | `J2` | Tín hiệu dữ liệu mic (đã bật `PULLDOWN` trong FPGA) |
| `L/R` | `JA4` | `G2` | Do `SW0` trên Basys 3 điều khiển (`0` = Trái, `1` = Phải) |
| `GND` | `JA5` | — | Mass 3.3V |
| `VDD` | `JA6` | — | Nguồn 3.3V lấy trực tiếp từ Pmod |

- **Lưu ý hướng micro:** Lỗ thu âm nhỏ trên bo INMP441 thường nằm ở **mặt sau** của mạch. Đừng cắm úp sát mặt lỗ này xuống breadboard hay dán băng keo che mất; hãy xoay hướng lỗ thu về phía người nói và đặt cách loa ít nhất **15–25 cm**.

### Bước 5: Đấu dây Ampli MAX98357A + Loa 8 Ω → Pmod JA (hàng dưới) + Nguồn 5V
| Chân MAX98357A | Nối vào đâu | Chân FPGA | Lưu ý |
|---|---|---|---|
| `BCLK` | `JA7` | `H1` | Dùng chung xung SCK với mic |
| `LRC` | `JA8` | `K2` | Dùng chung xung WS với mic |
| `DIN` | `JA9` | `H2` | Dữ liệu âm thanh I2S từ FPGA ra loa |
| `SD` | `JA10` | `G3` | Chân bật ampli (FPGA kéo mức cao khi chạy) |
| `GND` | **Thanh GND chung** (nối cùng `JA11` và `GND` nguồn 5V) | — | **Bắt buộc nối chung GND**, nếu thiếu tín hiệu I2S sẽ nhiễu/câm |
| `VIN` | **`+5V` của nguồn 5V rời** | — | **Không nối vào `JA12` (3.3V)** vì loa kéo dòng lớn làm sụt áp Basys 3 |
| `GAIN` | Để trống | — | Khuếch đại mặc định 9 dB |
| Cọc loa `+` / `−` | Hai dây của loa 8 Ω | — | Đấu thẳng vào loa, **không** nối dây nào của loa xuống `GND` |

### Bước 6: Đấu dây Màn hình LCD1602 (3.3V + I2C) → Pmod JB (hàng trên)
| Chân module I2C LCD | Cắm vào Pmod JB | Chân FPGA | Lưu ý |
|---|---|---|---|
| `SCL` | `JB1` | `A14` | Open-drain, đã bật `PULLUP` trong XDC |
| `SDA` | `JB2` | `A16` | Open-drain, đã bật `PULLUP` trong XDC |
| `GND` | `JB5` | — | Mass |
| `VCC` | `JB6` | — | Nguồn 3.3V lấy thẳng từ Pmod JB |

- Không cần mạch chuyển mức vì LCD1602 cấp cho đội thi là bản 3.3V. Code FPGA đã tự dò địa chỉ I2C **`0x27`**, nếu không thấy sẽ tự chuyển sang **`0x3F`**.

### Bước 7: Kiểm tra chéo 5 điểm trước khi bật điện
1. `JA12` (3.3V hàng dưới JA) đang **để trống**, chỉ có `VIN` của MAX98357A nối vào `+5V` rời.
2. `JA11` (GND của Basys 3), `GND` của MAX98357A và `GND` của nguồn 5V rời đã **nối chung 1 điểm**.
3. `INMP441 VDD` và `LCD VCC` đều lấy đúng **3.3V** (`JA6`, `JB6`), không nhầm sang 5V.
4. Không có chân dây nào chạm chập nhau trên breadboard hoặc ở đầu cọc loa.
5. Công tắc chế độ boot `JP1` trên Basys 3 để ở vị trí **JTAG** (hoặc QSPI vẫn nạp SRAM JTAG bình thường), công tắc nguồn ở vị trí `USB`.

### Bước 8: Cấp nguồn, nạp Bitstream và test cứng từng khối (chưa cần chạy Python)
1. Cắm cáp micro-USB từ Basys 3 vào laptop, bật công tắc nguồn trên Basys 3, sau đó bật nguồn 5V rời cho ampli.
2. Chạy đúp [FLASH_BASYS3.bat](FLASH_BASYS3.bat) (script tự nạp [voicebridge_top.bit](bitstream/voicebridge_top.bit) và tự đóng Hardware Manager để nhả cổng COM).
3. **Kiểm tra ngay 3 dấu hiệu trên bo Basys 3:**
   - **Test LCD1602:** **`LED15`** (ngoài cùng bên trái) sáng liên tục = I2C OK. LCD hiện `VoiceBridge 2026` / `Ready - Basys 3`. Nếu đèn nền sáng nhưng không thấy chữ (hoặc thấy ô vuông trắng): dùng tua-vít xoay từ từ **biến trở màu xanh** sau module I2C. Nếu `LED15` tắt: kiểm tra lại `JB1`, `JB2`, `JB5`, `JB6`.
   - **Test LED 7 đoạn:** Phải hiện chữ **`rEdy`** (dấu chấm ngoài cùng bên phải sáng khi LCD OK).
   - **Test Micro INMP441:** Gạt `SW0` xuống (`0`), nói "Alo, 1 2 3" → dải **`LED0..LED6`** nhảy theo giọng nói. Nếu im re: thử gạt `SW0` lên (`1`) hoặc kiểm tra `JA3`, `JA5`, `JA6`. Nếu sáng rực cả 7 đèn: đang cắm ngược `JA1 (SCK)` và `JA2 (WS)`.

### Bước 9: Chạy Server Python & kiểm tra toàn tuyến (Mic → Dịch → Loa + LCD)
1. Chạy đúp [START_VOICEBRIDGE.bat](START_VOICEBRIDGE.bat). Trình duyệt tự mở dashboard tại `http://127.0.0.1:8000`.
2. Kiểm tra góc phải trên web: badge xanh **`FPGA: COMx`** và pill **`LCD 0x27`** (hoặc `LCD 0x3F`) sáng xanh.
3. Chạy 3 bài test:
   - **`Test LCD`** → LCD vật lý đổi thành `VoiceBridge 2026` / `LCD Test OK!`.
   - **`Test Loa 440Hz`** (âm lượng `35–45%`) → loa kêu "bíp" trong, dải **`LED8..LED14`** nhấp nháy. Nếu `LED8..LED14` nhảy mà loa im: kiểm tra nguồn 5V vào `VIN`, `GND` chung và `JA10 (SD)`.
   - **`Dịch & Phát thử`** → gõ `"Xin chào ban giám khảo"` → loa Basys 3 đọc tiếng Anh và LCD hiện dòng tiếng Anh.
4. **Test giọng nói thật hoàn chỉnh (hỗ trợ cả 2 chế độ):**
   - **Thủ công (PTT):** Chọn **`Thủ công (Nút bấm)`** trên web (hoặc `SW1 = 0`). Bấm **`Bắt đầu nói` / `Dừng & Dịch ngay`** trên web, hoặc giữ **`BTNU`** (nói xong thả ra) / bấm **`BTND`** trên Basys 3.
   - **Tự động (Auto-VAD, +5 điểm thưởng):** Chọn **`Tự động (Auto-VAD)`** trên web (hoặc gạt `SW1 = 1`). Đợi 1 giây cho máy đo nền nhiễu rồi nói thẳng vào mic; dừng ~0.55 giây máy tự dịch và phát loa.
   - **Nút tiện ích thêm:** `BTNR` (phát lại câu vừa dịch), `BTNL` (đảo nhanh `VI→EN` / `EN→VI`).

### Bước 10: Hoàn thiện phần cứng & chuẩn bị đi chấm vòng 1
- **Gọn dây & chống tuột:** Bó riêng dây Pmod JA và Pmod JB bằng dây rút/băng keo điện; cố định Basys 3, breadboard và loa lên đế chắc chắn (đặt lỗ mic INMP441 cách loa xa nhất có thể).
- **Bảo mật khóa API/email (tránh trừ 10 điểm):** File [.gitignore](.gitignore) đã chặn `.env` và `recordings/`. Khi đẩy code lên GitHub, tuyệt đối không commit `.env`.
- **Chủ động mạng/offline:** Hệ thống hỗ trợ `STT` (`auto` Google → `faster-whisper` offline), `Dịch` (`Argos` offline / `MyMemory`), và `TTS` (`auto` / `Google TTS` cho VI & EN / `pyttsx3` offline cho EN / `Fish Audio API`).
- **Ôn phần hỏi đáp giám khảo:** Xem mục 5–7 trong [docs/HUONG_DAN_VA_BAO_VE.md](docs/HUONG_DAN_VA_BAO_VE.md).

## Cấu trúc thư mục

- `fpga/rtl/` — 12 module Verilog cho Basys 3 (`voicebridge_top.v`, `i2s_master.v`, `audio_player.v`, `audio_uart_streamer.v`, `uart_rx_demux.v`, `lcd1602_i2c.v`, `i2c_master.v`, `seven_seg_ctrl.v`, `debounce.v`, `vu_meter.v`, `uart_rx.v`, `uart_tx.v`).
- `fpga/constraints/` — Gán chân Basys 3 (`voicebridge_basys3.xdc`).
- `fpga/sim/` — 5 testbench tự kiểm tra (`tb_i2s_master.v`, `tb_audio_player.v`, `tb_audio_uart_streamer.v`, `tb_lcd1602_i2c.v`, `tb_voicebridge_top.v`).
- `fpga/tcl/` — Script chạy mô phỏng `xsim`, tạo project/build bitstream Vivado 2025.2 và nạp Basys 3.
- `bitstream/voicebridge_top.bit` — Bitstream đã tổng hợp sẵn (`WNS = +0.579 ns`, `WHS = +0.040 ns`, `0` DRC errors).
- `voicebridge/` — Server Python (DSP lọc nhiễu bằng NumPy, PyAV resampler, Adaptive VAD + khóa chống vọng âm, Argos Translate offline, MyMemory API, Google Web Speech / `faster-whisper`, Windows SAPI5 `pyttsx3`, giao diện Web offline).
- `docs/HUONG_DAN_VA_BAO_VE.md` — Hướng dẫn nối dây, vận hành, xử lý sự cố và Q&A bảo vệ trước ban giám khảo.
- `docs/SO_DO_DAU_DAY.html` — Sơ đồ đấu dây tương tác mở offline trực tiếp trên trình duyệt.
- [docs/verilog-course/index.html](docs/verilog-course/index.html) — **Trang Web Khóa học Verilog từ con số 0 (14 trang tương tác offline)**: mở trực tiếp bằng trình duyệt Chrome/Edge, có sẵn phòng thí nghiệm mô phỏng phần cứng từng bài, nút soi dòng mã nguồn thật và trắc nghiệm tự chấm điểm (bản Markdown gốc ở [docs/verilog-course/README.md](docs/verilog-course/README.md)).
- [docs/VERILOG_BRAINSTORM_MAP.html](docs/VERILOG_BRAINSTORM_MAP.html) — Bản đồ cây Brainstorm khóa học Verilog tương tác mở offline (bấm từng ô mở thẳng trang web bài giảng & tự đồng bộ tiến độ học).

## Chạy nhanh

1. **Sao chép cấu hình môi trường** (tùy chọn, dùng cho email MyMemory API):
   ```powershell
   Copy-Item .env.example .env
   ```
   > File `.env` đã được đưa vào `.gitignore` — **tuyệt đối không commit khóa API/email thật lên GitHub**.
2. **Cài thư viện Python**:
   ```powershell
   pip install -r requirements.txt
   ```
3. **Nạp bitstream lên Basys 3**: chạy `FLASH_BASYS3.bat` (cần Vivado 2025.2 ở `F:\Vivado\2025.2`).
4. **Khởi động hệ thống**: chạy `START_VOICEBRIDGE.bat` và mở `http://127.0.0.1:8000` (hoặc thêm `--sim` để thử giao diện không cần phần cứng).

## Kết quả kiểm thử (mô phỏng & phần mềm)

- **Vivado `xsim` (5/5 PASS):** `tb_i2s_master`, `tb_audio_player`, `tb_audio_uart_streamer`, `tb_lcd1602_i2c` (tự dò `0x27` → `0x3F`), `tb_voicebridge_top`.
- **Vivado 2025.2 Implementation:** `950` Slice LUTs (4.57%), `1276` Slice Registers (3.07%), `6` BRAM Tiles (12.00%), `WNS = +0.579 ns`, `WHS = +0.040 ns`, `0` DRC errors.
- **Python Pipeline (máy tính demo):** Google STT ~`573 ms` + Argos Translate offline ~`31 ms` + SAPI5 `pyttsx3` ~`123 ms` + PyAV resample ~`6 ms` (~`732 ms` tổng độ trễ xử lý AI).
