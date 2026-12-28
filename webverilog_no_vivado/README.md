# VoiceBridge 2026 — Chế Độ Không Phụ Thuộc Vivado (`WEBverilog.FPGA`)

Thư mục này tách riêng hoàn toàn khỏi bộ script Vivado gốc ở thư mục cha (`BUILD_FPGA.bat`, `FLASH_BASYS3.bat`, `START_VOICEBRIDGE.bat` được giữ nguyên 100%, không chỉnh sửa).

## So sánh nhanh

| Chế độ | Vị trí | Yêu cầu Vivado | Công cụ build & nạp FPGA |
| :--- | :--- | :--- | :--- |
| **Gốc (Vivado)** | `Voicebridge-Project\*.bat` | Cần AMD Vivado 2025.2 | `vivado.bat` + Vivado Hardware Manager |
| **Không cần Vivado** | `Voicebridge-Project\webverilog_no_vivado\*.bat` | **Không cần Vivado** | `WEBverilog.FPGA` (openXC7: `@yowasp/yosys` + `nextpnr-xilinx` + `xc7frames2bit`) + `basys3-jtag.exe` (FTDI D2XX, không cần Zadig) |

## Các file thực thi trong `webverilog_no_vivado\`

1. **`START_VOICEBRIDGE.bat`** *(Khởi chạy 1-click không cần Vivado)*
   - Tự động tìm `WEBverilog.FPGA` nằm cùng cấp thư mục (`..\WEBverilog.FPGA`, hoặc biến môi trường `WEBVERILOG_DIR`).
   - Tự biên dịch `basys3-jtag.exe` (FTDI D2XX, giữ nguyên cổng COM UART, không cần Zadig) nếu chưa có.
   - Tự dò bo **Digilent Basys 3** đang cắm và nạp bitstream vào SRAM (~3 giây, `DONE=HIGH`).
   - Tự tạo môi trường ảo `webverilog_no_vivado\.venv`, cài `requirements.txt`, và tự tải sẵn 2 model dịch offline **Argos Translate** (`vi -> en`, `en -> vi`) kèm cấu hình `ARGOS_CHUNK_TYPE=MINISBD` tương thích PyTorch 2.6+.
   - Tự lọc các xung nhiễu ngắn/im lặng và tự phục hồi mượt về trạng thái `IDLE` khi STT không nghe rõ thay vì kẹt ở trạng thái `ERROR`.
   - Khởi động server VoiceBridge và mở Dashboard tại `http://127.0.0.1:8000`.
   - Các tham số tùy chọn:
     - `START_VOICEBRIDGE.bat --rebuild` — Build lại bitstream mới nhất từ `..\fpga\rtl\*.v` bằng `WEBverilog.FPGA` openXC7 trước khi nạp & chạy server.
     - `START_VOICEBRIDGE.bat --no-flash` — Bỏ qua bước nạp JTAG, chỉ mở server Python.
     - `START_VOICEBRIDGE.bat --sim` — Chạy chế độ giả lập không cần cắm Basys 3.
     - `START_VOICEBRIDGE.bat --ide` — Mở kèm giao diện Web IDE `WEBverilog.FPGA` (`http://127.0.0.1:8080`).

2. **`BUILD_FPGA_WEBVERILOG.bat`**
   - Build toàn bộ 12 module Verilog trong `..\fpga\rtl\*.v` + ràng buộc `..\fpga\constraints\voicebridge_basys3.xdc` ra file `webverilog_no_vivado\build\voicebridge_top.bit` bằng `WEBverilog.FPGA` openXC7 (không ghi đè file `..\bitstream\voicebridge_top.bit` của Vivado).

3. **`FLASH_BASYS3_WEBVERILOG.bat`**
   - Nạp file `webverilog_no_vivado\build\voicebridge_top.bit` (hoặc tự dự phòng sang `..\bitstream\voicebridge_top.bit`) trực tiếp xuống Basys 3 qua FTDI D2XX (không cần Vivado, không cần Zadig).

4. **`OPEN_WEBVERILOG_IDE.bat`**
   - Đồng bộ toàn bộ mã nguồn `..\fpga\{rtl,constraints,sim}` sang `WEBverilog.FPGA\projects\voicebridge_project\` (chỉ đọc thư mục gốc) rồi mở Web IDE `WEBverilog.FPGA`.
