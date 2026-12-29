# Nhánh C · Bài 09: `i2s_master.v` — Giao tiếp Âm thanh I2S Song Công (Mic INMP441 & Loa MAX98357A)

> **File mã nguồn:** [fpga/rtl/i2s_master.v](../../fpga/rtl/i2s_master.v) (122 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 01 (Gốc rễ)` ──▶ **`Bài 09 (i2s_master.v)`** ──▶ `Bài 12 (voicebridge_top.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01, 02, 05)
- **Đồng bộ 2-FF (`sd_sync <= {sd_sync[0], i2s_sd}`)** từ Bài 02 `debounce.v` — vì chân dữ liệu `SD` từ micro INMP441 đi qua dây cắm ngoài bo vào FPGA!
- **Thanh ghi dịch (Shift Register)** từ Bài 05 `uart_tx/rx.v` — nhưng cẩn thận: UART truyền **LSB trước**, còn **I2S truyền MSB trước** (`bit 23` đi trước, `bit 0` đi sau!).
- **Tạo xung 1 chu kỳ** (`left_valid`, `right_valid`, `tx_req`) từ Bài 01.

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Chuẩn Philips I2S 64-bit:** Vì sao 1 khung âm thanh stereo có **64 nhịp SCK** (32 nhịp kênh Trái `WS=0` + 32 nhịp kênh Phải `WS=1`), và quy tắc **"MSB trễ 1 nhịp sau khi WS đổi"**!
2. **Kỹ thuật tạo sườn xung bằng bộ chia (`sck_rise`, `sck_fall`) trong cùng 1 miền clock 100 MHz** — tuyệt đối KHÔNG lấy `i2s_sck` làm clock trong `always @(posedge i2s_sck)`!
3. **Song công (Full-Duplex) trên 1 Master duy nhất:** Cùng 1 cặp xung `SCK`/`WS` vừa hút mẫu từ micro INMP441 (`i2s_sd`), vừa đẩy mẫu ra loa MAX98357A (`i2s_dout`)!

---

## 3. Biểu đồ sóng chuẩn Philips I2S (Hiểu hình này là hiểu toàn bộ file!)

```text
WS  (48.828 kHz): ──────┐                                             ┌───────────
                  Phải  │                 Kênh TRÁI (WS = 0)          │ Kênh PHẢI (WS = 1)
                        └─────────────────────────────────────────────┘
bit_cnt (0..63):   63   │ 0  │ 1  │ 2  │ ... │ 24 │ 25..31 │ 32 │ 33 │ 34 │ ... │ 56 │ 57..63
slot (bit[4:0]):   31   │ 0  │ 1  │ 2  │ ... │ 24 │ 25..31 │  0 │  1 │  2 │ ... │ 24 │ 25..31
                        ▼    ▼    ▼           ▼             ▼    ▼
Dữ liệu SD/DOUT:        0   b23  b22   ...   b0    0..0     0   b23  b22  ...   b0    0..0
                       ▲    └─────── 24 bit âm thanh ─────┘ ▲
                  Khe 0: TRỄ 1 NHỊP!                   Khe 0 kênh phải: TRỄ 1 NHỊP!
```

**3 con số cốt lõi tạo nên tần số lấy mẫu của VoiceBridge:**
1. `CLK_DIV_HALF = 16`: Cứ `16` nhịp `100 MHz`, `i2s_sck` đảo trạng thái 1 lần (`0→1` hoặc `1→0`). Vậy 1 chu kỳ `SCK` dài `16 × 2 = 32` clock → $f_{\text{SCK}} = \frac{100\text{ MHz}}{32} = \mathbf{3.125\text{ MHz}}$.
2. Mỗi khung stereo gồm **64 nhịp `SCK`** (32 nhịp Trái + 32 nhịp Phải) → tần số lấy mẫu:
   $$F_s = \frac{3.125\text{ MHz}}{64} = \frac{100\text{ MHz}}{2048} = \mathbf{48\,828.125\text{ Hz}}$$
   *(Nhớ lại Bài 08: đó chính là nguồn gốc con số **2048 clock/mẫu** và `FS_FPGA = 100_000_000 / 2048` trong code Python!)*
3. **Quy tắc sườn xung của I2S:**
   - **Sườn xuống `sck_fall` (`SCK: 1 → 0`)**: Bên phát **đổi dữ liệu** (`i2s_ws` và `i2s_dout`).
   - **Sườn lên `sck_rise` (`SCK: 0 → 1`)**: Bên nhận **đọc/lấy mẫu dữ liệu** (`i2s_sd`) đúng giữa bit khi điện áp đã ổn định!

---

## 4. Mổ xẻ từng đoạn code trong `fpga/rtl/i2s_master.v`

### Phần 1: Tạo `sck_rise`, `sck_fall` & Tách chỉ số `slot` / `channel` (Dòng 36–52)
```verilog
    reg [DW-1:0] div_cnt;      // 4 bit (0..15) voi CLK_DIV_HALF=16
    reg [5:0]    bit_cnt;      // 6 bit (0..63): dem 64 khe SCK trong 1 khung!
    reg [1:0]    sd_sync;      // Dong bo 2-FF cho chan mic_sd (on lai Bai 02!)
    reg [23:0]   shift;        // Thanh ghi dich nhan tu mic
    reg [23:0]   tx_shift;     // Thanh ghi dich phat ra loa
    reg [23:0]   tx_hold_r;    // Giu mau kenh phai cho nua sau cua khung

    wire       tick     = (div_cnt == CLK_DIV_HALF - 1);
    wire       sck_rise = tick & ~i2s_sck;   // Sap dao tu 0 -> 1!
    wire       sck_fall = tick &  i2s_sck;   // Sap dao tu 1 -> 0!
    wire [5:0] bit_next = bit_cnt + 6'd1;

    wire [4:0] slot      = bit_cnt[4:0];     // Vi tri khe 0..31 trong moi kenh
    wire       channel   = bit_cnt[5];       // 0 = Trai (0..31), 1 = Phai (32..63)
    wire [4:0] slot_next = bit_next[4:0];
```
**Hãy để ý 2 tuyệt chiêu cực đẹp trong đoạn này:**
1. **`sck_rise` và `sck_fall` là xung cho phép (Clock Enable) chạy trên clock 100 MHz**, chứ KHÔNG phải tạo miền clock mới `always @(posedge i2s_sck)`! Trong FPGA, giữ toàn bộ mạch chạy chung 1 clock 100 MHz (`Single Clock Domain`) giúp không bao giờ bị lỗi Timing hay lỗi CDC (Clock Domain Crossing)!
2. **Cách `bit_cnt` 6-bit tự chia đôi thành `channel` và `slot`:**
   - Bit cao nhất `bit_cnt[5]` bằng `0` suốt từ `0..31` (kênh Trái) và tự bật thành `1` suốt từ `32..63` (kênh Phải) — tức `bit_cnt[5]` **CHÍNH LÀ tín hiệu `WS`**!
   - 5 bit thấp `bit_cnt[4:0]` tự chạy lặp lại `0..31` cho cả hai kênh! Không cần viết hai bộ đếm riêng!

### Phần 2: Sườn xuống `sck_fall` — Cập nhật `WS` và đẩy dữ liệu ra Loa `i2s_dout` (Dòng 85–104)
```verilog
            if (sck_fall) begin
                bit_cnt <= bit_next;
                i2s_ws  <= bit_next[5];

                if (bit_next == 6'd0) begin           // Dau khung (slot 0 kenh trai)
                    tx_shift  <= tx_left;             // Chot mau phat kenh trai
                    tx_hold_r <= tx_right;            // Cat giu mau kenh phai
                    tx_req    <= 1'b1;                // Bao audio_player chuan bi mau tiep theo!
                    i2s_dout  <= 1'b0;                // Khe 0 la khe tre -> xuat 0
                end else if (bit_next == 6'd32) begin // Dau kenh phai (slot 0 kenh phai)
                    tx_shift  <= tx_hold_r;           // Nap mau kenh phai da cat giu
                    i2s_dout  <= 1'b0;                // Khe 0 la khe tre -> xuat 0
                end else if (slot_next >= 5'd1 && slot_next <= 5'd24) begin
                    i2s_dout  <= tx_shift[23];        // Day MSB (bit 23) ra truoc!
                    tx_shift  <= {tx_shift[22:0], 1'b0}; // Dich trai 1 bit
                end else begin
                    i2s_dout  <= 1'b0;                // Cac khe 25..31 dem bang 0
                end
            end
```
**Tại sao lại kiểm tra `bit_next` và `slot_next` thay vì `bit_cnt`?**
- Vì đúng sườn xuống này `bit_cnt` đang chuẩn bị chuyển sang `bit_next` (do dùng `<=` đồng thời — ôn lại Bài 01!). Nên `i2s_ws` và `i2s_dout` phải xuất ra dữ liệu của **khe sắp bắt đầu (`slot_next`)** để sẵn sàng cho MAX98357A đọc ở sườn lên tiếp theo (`160 ns` sau đó)!
- **Liên kết với Bài 07 (`audio_player.v`):** Khi `bit_next == 6'd0`, `tx_req <= 1'b1` báo cho `audio_player` lấy mẫu kế tiếp từ BRAM FIFO; `audio_player` mất đúng 2 nhịp `100 MHz` (`20 ns`) để đưa mẫu mới lên `tx_left`/`tx_right` — trong khi khung hiện tại còn tận **`20.460 ns`** nữa mới quay lại `bit_next == 6'd0`, nên mẫu mới luôn chờ sẵn từ rất sớm!

### Phần 3: Sườn lên `sck_rise` — Thu 24 bit từ Micro INMP441 (`i2s_sd`) (Dòng 106–118)
```verilog
            if (sck_rise && slot >= 5'd1 && slot <= 5'd24) begin
                shift <= {shift[22:0], sd_sync[1]};    // Dich trai: bit 23 vao truoc!
                if (slot == 5'd24) begin
                    if (channel == 1'b0) begin
                        left_data  <= {shift[22:0], sd_sync[1]};
                        left_valid <= 1'b1;
                    end else begin
                        right_data  <= {shift[22:0], sd_sync[1]};
                        right_valid <= 1'b1;
                    end
                end
            end
```
**Chú ý 1 chi tiết cực kỳ sắc sảo ở dòng 111 & 114:**
- Ở khe cuối cùng `slot == 5'd24`, bit thứ 24 (`b0`) nằm ở `sd_sync[1]`, còn 23 bit trước đó (`b23..b1`) đang nằm ở `shift[22:0]`.
- Nếu viết nhầm `left_data <= shift;` thì sẽ bị **thiếu mất bit cuối cùng `sd_sync[1]`** (vì `shift <= ...` dùng `<=` nên đến hết nhịp clock này `shift` mới cập nhật!).
- Vì thế code viết chính xác **`left_data <= {shift[22:0], sd_sync[1]};`** để gom đủ trọn vẹn cả 24 bit rồi nháy `left_valid <= 1'b1` (hoặc `right_valid <= 1'b1`) ngay trong cùng nhịp đó!

---

## 5. Tự kiểm tra & Câu hỏi giám khảo
1. **Tại sao trong I2S lại bỏ qua khe `slot == 0` mà bắt đầu đọc/ghi từ `slot == 1` đến `slot == 24`?**
   > *Trả lời:* Theo chuẩn Philips I2S (mà cả INMP441 lẫn MAX98357A đều tuân thủ), bit MSB bị trễ đúng 1 chu kỳ SCK sau khi đường `WS/LRC` đổi mức. Khe `slot == 0` là khe trễ đó; 24 bit dữ liệu nằm từ khe 1 đến khe 24; khe 25–31 là phần đệm bằng 0.
2. **Trong VoiceBridge, micro INMP441 chỉ là micro mono (1 kênh), tại sao `i2s_master` vẫn đọc cả `left_data` lẫn `right_data`?**
   > *Trả lời:* Vì INMP441 có chân chọn kênh `L/R` (nối với `JA4`, do `SW0` điều khiển): nếu `SW0 = 0` mic gửi dữ liệu vào khe Trái (`left_data`), nếu `SW0 = 1` mic gửi vào khe Phải (`right_data`). Đọc cả 2 kênh giúp người dùng gạt `SW0` đổi kênh mic ngay trên bo mạch mà không cần nạp lại code.

---

## Điều hướng Cây Brainstorm
- [← Bài 01: Gốc rễ Verilog](01-goc-re-verilog.md) | [↑ Bản đồ Brainstorm](README.md) | **Hoàn tất Nhánh C!** Chuyển sang **Nhánh D (Màn hình LCD1602 I2C)**: [→ Bài 10: `i2c_master.v`](10-i2c-master.md)
