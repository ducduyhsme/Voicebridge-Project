# VoiceBridge Chip Challenge 2026 — Vòng 1 (Việt → Anh trên FPGA Basys 3)

## 1. Kiến trúc tổng thể
```text
INMP441 (I2S Mic, Pmod JA trên)
   └─► Basys 3 (Artix-7 xc7a35tcpg236-1)
         ├─ i2s_master.v          : Master I2S 48.828 kHz (SCK 3.125 MHz)
         ├─ audio_uart_streamer.v : Gửi mẫu 21-bit + credit + telemetry nút/LCD (2 Mbaud)
         ├─ uart_rx_demux.v       : Tách luồng âm thanh / LCD (0x7E) / trạng thái (0x7C) / độ trễ (0x7B)
         ├─ audio_player.v        : FIFO BRAM 8192 mẫu + điều khiển luồng credit
         ├─ lcd1602_i2c.v         : I2C open-drain PCF8574 (tự dò 0x27 → 0x3F), double-buffer không nhấp nháy
         ├─ seven_seg_ctrl.v      : LED 7 đoạn hiển thị rEC / trAn / PLAy / Err / độ trễ S.CC
         └─ debounce.v            : Chống rung BTNU/D/L/R và SW[3:0]
   └─► USB-UART 2 Mbaud (cáp micro-USB)
         └─► Python Server (FastAPI + WebSocket tại http://127.0.0.1:8000)
               ├─ AdaptiveVAD     : Tự phát hiện giọng nói + khóa chống vọng âm khi phát loa (+5 điểm thưởng)
               ├─ DSP (NumPy)     : Lọc thông dải 85–7200 Hz + khử nhiễu phổ STFT + PyAV resample
               ├─ STT             : Google Web Speech (~500 ms) + dự phòng faster-whisper offline
               ├─ Dịch            : Argos Translate offline (~34 ms warm) / MyMemory API
               └─ TTS             : Windows SAPI5 (pyttsx3) + lameenc MP3 + phát về MAX98357A
```

---

## 2. Sơ đồ nối dây phần cứng (Basys 3)

### 2.1. Micro INMP441 → Pmod JA (hàng trên)
| Chân INMP441 | Pmod JA | Chân FPGA | Ghi chú |
|---|---|---|---|
| SCK | JA1 | J1 | Clock I2S 3.125 MHz |
| WS | JA2 | L2 | Word Select 48.828 kHz |
| SD | JA3 | J2 | Có `PULLDOWN TRUE` trong XDC |
| L/R | JA4 | G2 | Điều khiển bởi `SW0` (0=Trái, 1=Phải) |
| GND | JA5 | — | Mass |
| VDD | JA6 | — | 3.3V |

### 2.2. Ampli MAX98357A → Pmod JA (hàng dưới) + Nguồn 5V rời
| Chân MAX98357A | Nối vào | Chân FPGA | Ghi chú |
|---|---|---|---|
| BCLK | JA7 | H1 | Dùng chung SCK với mic |
| LRC | JA8 | K2 | Dùng chung WS với mic |
| DIN | JA9 | H2 | Dữ liệu âm thanh I2S ra loa |
| SD | JA10 | G3 | Bật/tắt ampli (mức cao khi chạy) |
| GND | JA11 **và GND nguồn 5V** | — | **Bắt buộc nối chung GND!** |
| VIN | Nguồn 5V rời (lab) | — | **Không lấy nguồn từ Pmod 3.3V** |
| GAIN | Để trống | — | Khuếch đại mặc định 9 dB |
| Loa + / Loa − | Loa 8 Ω | — | Không nối chân nào xuống GND |

### 2.3. Màn hình LCD1602 bản 3.3V (module I2C PCF8574) → Pmod JB
| Chân I2C LCD | Pmod JB | Chân FPGA | Ghi chú |
|---|---|---|---|
| SCL | JB1 | A14 | Open-drain, `PULLUP TRUE` |
| SDA | JB2 | A16 | Open-drain, `PULLUP TRUE` |
| GND | JB5 | — | Mass |
| VCC | JB6 | — | 3.3V |

> Code FPGA tự động dò địa chỉ **`0x27`**, nếu NACK tự chuyển sang **`0x3F`** và tự phục hồi bus I2C (9 xung SCL) sau khi reset.

---

## 3. Điều khiển & Đèn báo trên Basys 3
| Thành phần | Chức năng |
|---|---|
| `BTNC` | Reset toàn hệ thống |
| `BTNU` | Nhấn giữ để nói (Push-To-Talk), thả ra để dịch và phát loa |
| `BTND` | Nhấn 1 lần bắt đầu ghi, nhấn lần nữa để dừng và dịch |
| `BTNL` | Đổi chiều dịch `VI → EN` / `EN → VI` |
| `BTNR` | Phát lại câu vừa dịch trên loa Basys 3 & LCD |
| `SW0` | Chọn kênh mic INMP441 (`0`=Trái, `1`=Phải) |
| `SW1` | `0`=PTT nút bấm, `1`=Auto-VAD tự động (+5 điểm thưởng) |
| `SW2` | `0`=Việt → Anh, `1`=Anh → Việt |
| `SW3` | `1`=Bật lọc nhiễu DSP |
| `LED0..6` | Thanh VU âm lượng mic (~12 dB/LED) |
| `LED7` | Sáng khi đang thu âm / Listening |
| `LED8..14` | Thanh VU âm lượng phát loa (~12 dB/LED) |
| `LED15` | Sáng liên tục khi phát hiện LCD1602 I2C thành công |
| LED 7 đoạn | `rEdy` / `rEC` / `trAn` / `PLAy` / `Err` hoặc độ trễ `S.CC` (vd `1.42` giây) |

---

## 4. Quy trình chạy nhanh (2 bước)
1. **Nạp bitstream lên Basys 3**: chạy [FLASH_BASYS3.bat](../FLASH_BASYS3.bat) (script tự đóng Vivado Hardware Manager sau khi nạp để nhả cổng COM).
2. **Khởi động hệ thống dịch**: chạy [START_VOICEBRIDGE.bat](../START_VOICEBRIDGE.bat) và mở trình duyệt tại `http://127.0.0.1:8000`.
   - Muốn chạy thử giao diện & AI không cần mạch FPGA: `START_VOICEBRIDGE.bat --sim`.

---

## 5. Giao thức UART 2 Mbaud (Điểm nhấn kỹ thuật)
- **Tự đồng bộ**: Chỉ byte đầu của mẫu âm thanh có `bit[7] = 1`. Mọi byte điều khiển đều có `bit[7] = 0`. Nếu mất/nhiễu 1 byte, bộ thu tự bắt lại đúng khung ngay ở gói kế tiếp.
- **Chiều Laptop → FPGA (`uart_rx_demux.v`)**:
  - `[1 s23..s17][0 s16..s10][0 s9..s3]` → mẫu âm thanh 21-bit vào FIFO BRAM.
  - `0x7F` → xóa FIFO phát loa.
  - `0x7E` + 32 byte ASCII (`0x20..0x7D`) → cập nhật double-buffer LCD1602.
  - `0x7C` + 1 byte → trạng thái hệ thống cho LED 7 đoạn & `LED7`.
  - `0x7B` + 2 byte → độ trễ giây/phần trăm giây hiển thị trên LED 7 đoạn.
- **Chiều FPGA → Laptop (`audio_uart_streamer.v`)**:
  - Tối đa **1 byte điều khiển / khung 2048 clock**: `1500 clk` (3 byte mic) + `500 clk` (1 byte điều khiển) = `2000 clk < 2048 clk` → **chứng minh toán học không bao giờ tràn mic**.
  - Ưu tiên: `0x4B` (credit 256 mẫu) > `0x00..0x3F` (nút/công tắc) > `0x60..0x6F` (trạng thái LCD/NR/overflow).

---

## 6. Xử lý sự cố nhanh
| Hiện tượng | Cách kiểm tra |
|---|---|
| `FPGA: Chưa kết nối` | Đóng Vivado Hardware Manager; kiểm tra cáp micro-USB FTDI |
| `LED15` tắt (LCD không hiện) | Kiểm tra nguồn 3.3V JB6, GND JB5, dây JB1=SCL / JB2=SDA, xoay biến trở tương phản xanh sau module I2C |
| Loa im nhưng `LED8..14` nhảy | Kiểm tra nguồn 5V rời vào VIN, nối chung GND nguồn 5V với JA11, dây JA10 (SD) |
| Loa phát bị vọng vào VAD | Hệ thống đã có echo lockout 350 ms sau phát; giảm âm lượng loa (35–50%) và đặt mic xa loa |
| Lỗi dịch MyMemory | Chuyển về `Argos (Offline)` trên Web UI (~34 ms, không tốn quota internet) |

---

## 7. Gợi ý trả lời Ban giám khảo (Q&A)
1. **Tại sao FPGA dùng chung SCK/WS cho cả mic INMP441 và ampli MAX98357A?**
   - Cả hai đều theo chuẩn Philips I2S (MSB trễ 1 nhịp WS), chạy cùng tần số lấy mẫu `48.828 kHz` (`100 MHz / 32 / 64`). Dùng chung một `i2s_master` giúp giảm tài nguyên, tránh lệch pha và đảm bảo song công ổn định.
2. **Tại sao không bị tràn bộ đệm khi phát loa qua UART?**
   - Sử dụng điều khiển luồng theo **credit**: Laptop gửi trước 7680 mẫu vào FIFO BRAM 8192 mẫu; cứ phát xong 256 mẫu FPGA gửi lại 1 byte `0x4B`, laptop mới gửi thêm đúng 256 mẫu. Lệch clock giữa laptop và Basys 3 không bao giờ gây tràn/cạn FIFO.
3. **Tại sao LCD1602 không nhấp nháy khi cập nhật liên tục?**
   - `lcd1602_i2c.v` dùng **double-buffer 32 byte** (`stage_mem` → `disp_mem`) và ghi đè trực tiếp từ địa chỉ `0x80` và `0xC0`, không dùng lệnh xóa toàn màn hình `0x01` sau khi khởi tạo.
4. **Cơ chế điểm thưởng +5 (VAD & lọc nhiễu) hoạt động ra sao?**
   - `AdaptiveVAD` theo dõi năng lượng trong băng tần giọng nói `150–3500 Hz`, tự cập nhật nền nhiễu (noise floor) khi im lặng, giữ pre-roll `0.35 s` để không mất âm đầu và khóa chống vọng khi loa đang phát. Trước khi đưa vào STT, `dsp.py` lọc thông dải `85–7200 Hz` và khử nhiễu phổ STFT bằng NumPy.
5. **Làm sao đạt độ trễ ≤ 3 giây?**
   - Dùng **Argos Translate nạp sẵn vào RAM** (warm ~34 ms), **Windows SAPI5 `pyttsx3` chạy luồng COM riêng** (~120 ms) và **Google Web Speech** (~500 ms) — tổng thời gian xử lý AI dưới **1 giây** trên máy tính demo.
