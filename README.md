# VoiceBridge Chip Challenge 2026 — Vòng 1 (Việt → Anh trên FPGA Basys 3)

Hệ thống dịch giọng nói **Việt → Anh** thời gian thực sử dụng **Digilent Basys 3 (Artix-7 `xc7a35tcpg236-1`)**, micro I2S **INMP441**, ampli I2S **MAX98357A** + loa 8 Ω, màn hình **LCD1602 3.3V (I2C PCF8574)** và server Python (**FastAPI + WebSocket**).

```text
INMP441 (I2S Mic) → Basys 3 (I2S Master 48.828 kHz) → USB-UART 2 Mbaud
→ Python Server (VAD + Lọc nhiễu STFT + STT + Argos/MyMemory + SAPI5 TTS)
→ Basys 3 (BRAM FIFO + LCD1602 I2C + LED 7 đoạn) → MAX98357A (Loa 8 Ω) + LCD1602
```

## Cấu trúc thư mục

- `fpga/rtl/` — 12 module Verilog cho Basys 3 (`voicebridge_top.v`, `i2s_master.v`, `audio_player.v`, `audio_uart_streamer.v`, `uart_rx_demux.v`, `lcd1602_i2c.v`, `i2c_master.v`, `seven_seg_ctrl.v`, `debounce.v`, `vu_meter.v`, `uart_rx.v`, `uart_tx.v`).
- `fpga/constraints/` — Gán chân Basys 3 (`voicebridge_basys3.xdc`).
- `fpga/sim/` — 5 testbench tự kiểm tra (`tb_i2s_master.v`, `tb_audio_player.v`, `tb_audio_uart_streamer.v`, `tb_lcd1602_i2c.v`, `tb_voicebridge_top.v`).
- `fpga/tcl/` — Script chạy mô phỏng `xsim`, tạo project/build bitstream Vivado 2025.2 và nạp Basys 3.
- `bitstream/voicebridge_top.bit` — Bitstream đã tổng hợp sẵn (`WNS = +0.579 ns`, `WHS = +0.040 ns`, `0` DRC errors).
- `voicebridge/` — Server Python (DSP lọc nhiễu bằng NumPy, PyAV resampler, Adaptive VAD + khóa chống vọng âm, Argos Translate offline, MyMemory API, Google Web Speech / `faster-whisper`, Windows SAPI5 `pyttsx3`, giao diện Web offline).
- `docs/HUONG_DAN_VA_BAO_VE.md` — Hướng dẫn nối dây, vận hành, xử lý sự cố và Q&A bảo vệ trước ban giám khảo.
- `docs/SO_DO_DAU_DAY.html` — Sơ đồ đấu dây tương tác mở offline trực tiếp trên trình duyệt.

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
