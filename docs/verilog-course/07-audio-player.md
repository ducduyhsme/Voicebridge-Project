# Nhánh B · Bài 07: `audio_player.v` — Bộ đệm FIFO BRAM 8192 Mẫu & Cơ chế Credit

> **File mã nguồn:** [fpga/rtl/audio_player.v](../../fpga/rtl/audio_player.v) (142 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 05 (uart_rx.v)` + `Bài 06 (uart_rx_demux.v)` ──▶ **`Bài 07 (audio_player.v)`** ──▶ `Bài 08 (audio_uart_streamer.v)` & `Bài 12 (voicebridge_top.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01, 05, 06)
- `uart_rx.v` (Bài 05) nhận từng byte 2 Mbaud từ chân `RsRx`.
- `uart_rx_demux.v` (Bài 06) bóc byte thành `audio_data[23:0]` + `audio_valid`, `audio_flush`, và các tín hiệu LCD/Status/Latency.
- Toán tử AND thu gọn `&rd_cnt` (Bài 01): chỉ bằng `1` khi mọi bit của `rd_cnt` đều là `1`.

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Gọi và nối dây module con (Module Instantiation):** Cách lắp `uart_rx` + `uart_rx_demux` vào bên trong `audio_player`.
2. **Hàng đợi vòng FIFO (First-In, First-Out) trên Block RAM (BRAM):** Tại sao 8192 × 24 bit (~196 Kbit) không tốn Flip-Flop mà tự động tổng hợp thành đúng **6 ô Block RAM36E1** trong Artix-7!
3. **Độ trễ đọc 1 chu kỳ của Block RAM (`rd_q` + `rd_pending`)**.
4. **Điều khiển luồng bằng Credit (Credit-Based Flow Control):** Bí quyết giúp âm thanh không bao giờ rè/đứt hay tràn bộ đệm dù đồng hồ laptop và FPGA chạy lệch nhau!

---

## 3. Ẩn dụ đời thực: Vì sao cần FIFO + Credit?

Hãy tưởng tượng:
- **Laptop (Windows + Python)** giống như người đổ nước từng xô (lúc nhanh lúc chậm vì Windows còn bận chạy trình duyệt, antivirus...).
- **Loa MAX98357A (`i2s_master`)** giống như cái vòi uống nước **đều đặn tuyệt đối**: cứ đúng `20.48 µs` (`48.828` lần/giây) là đòi uống đúng 1 ngụm (`play_req = 1`).

Nếu đổ thẳng từ Laptop ra Loa → âm thanh sẽ khựng giật liên tục!
Do đó ta đặt một **bể chứa trung gian (FIFO)** đựng được **8192 mẫu** ($\approx \frac{8192}{48828} \approx \mathbf{168\text{ ms}}$ âm thanh):
1. Lúc bắt đầu phát, Python đổ trước vào bể **7680 mẫu** (`INITIAL_SAMPLES`, gần đầy bể nhưng chừa 512 chỗ trống an toàn).
2. Loa bắt đầu uống đều đặn từ đáy bể.
3. Cứ mỗi khi Loa uống xong **256 mẫu**, `audio_player` nháy 1 xung **`credit = 1`**. Khối gửi (Bài 08) nhận xung đó và bắn lên Laptop 1 byte `0x4B` (`'K'`).
4. Laptop thấy 1 byte `0x4B` là biết: *"À, bể vừa trống thêm đúng 256 chỗ!"* → lập tức đổ thêm đúng **256 mẫu**!
5. **Kết quả:** Bể nước không bao giờ tràn (overflow) và cũng không bao giờ cạn giữa câu nói!

---

## 4. Mổ xẻ từng đoạn code trong `fpga/rtl/audio_player.v`

### Phần 1: Gọi module con `uart_rx` và `uart_rx_demux` (Dòng 43–75)
```verilog
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk  (clk),
        .rst  (rst),
        .rxd  (uart_rxd),
        .data (rx_data),
        .valid(rx_valid)
    );

    uart_rx_demux u_demux (
        .clk         (clk),
        .rst         (rst),
        .rx_data     (rx_data),
        .rx_valid    (rx_valid),
        .audio_data  (wr_data),
        .audio_valid (wr_en),
        .audio_flush (flush),
        ... // nối thẳng các chân lcd_*, host_*, lat_* ra cổng của audio_player
    );
```
- Cú pháp `.ten_chan_con(ten_day_cha)` gọi là **Named Port Connection** (nối dây theo tên) — siêu dễ đọc và không sợ nhầm thứ tự chân!
- Dây `rx_data` và `rx_valid` nối đầu ra của `u_rx` thẳng vào đầu vào của `u_demux` như hàn chân 2 con IC trên mạch in.

### Phần 2: Mảng bộ nhớ Block RAM 8192 × 24 bit (Dòng 80–96)
```verilog
    localparam DEPTH = 1 << ADDR_W;   // 1 << 13 = 8192 ô nhớ

    reg [23:0]       mem [0:DEPTH-1]; // Mảng 8192 phần tử, mỗi phần tử 24 bit
    reg [ADDR_W-1:0] wptr, rptr;      // Con trỏ ghi & con trỏ đọc (13 bit: 0..8191)
    reg [ADDR_W:0]   count;           // Số mẫu đang có trong bể (14 bit: 0..8192!)
    reg [23:0]       rd_q;
    reg              rd_pending;

    wire clear = rst | flush | ~enable;
    wire full  = (count == DEPTH);
    assign fifo_empty = (count == 0);

    wire do_wr = wr_en & ~full & enable;
    wire do_rd = play_req & ~fifo_empty & enable;

    always @(posedge clk) begin
        if (do_wr) mem[wptr] <= wr_data;
        rd_q <= mem[rptr];
    end
```
**3 chi tiết phần cứng cực kỳ đáng giá ở đoạn này (rất dễ ghi điểm khi giám khảo hỏi!):**
1. **Tại sao `wptr`/`rptr` rộng 13 bit (`[12:0]`) mà `count` phải rộng 14 bit (`[13:0]`)?**
   - Vì địa chỉ chạy từ `0` đến `8191` (chỉ cần 13 bit, và khi `8191 + 1` nó tự quay vòng về `0` — tạo thành **bộ đệm vòng / Ring Buffer**!).
   - Còn số lượng phần tử `count` có thể đạt đúng **`8192`** (khi bể đầy `full`), mà 13 bit tối đa chỉ chứa được `8191`, nên `count` bắt buộc có **14 bit** (`[ADDR_W:0]`).
2. **Tại sao khối `always @(posedge clk)` đọc/ghi `mem` (Dòng 93–96) lại tách riêng và KHÔNG có `if (rst)`?**
   - Vì **Block RAM vật lý bên trong Artix-7 không có chân reset toàn bộ 8192 ô cùng lúc**! Viết đúng khuôn mẫu "ghi đồng bộ + đọc đồng bộ vào `rd_q`, không reset mảng `mem`" giúp Vivado tự động nhận ra và đúc nó vào **6 khối RAMB36E1** chuyên dụng (chỉ tốn 12% BRAM, **0 Flip-Flop** cho mảng 196.608 bit này!).
3. **Cơ chế `rd_pending` (Dòng 119–126):**
   ```verilog
            rd_pending <= do_rd;
            if (rd_pending) begin
                play_sample <= rd_q;
                play_valid  <= 1'b1;
            end else if (play_req & fifo_empty) begin
                play_sample <= 24'd0;          // het du lieu -> im lang (0)
                play_valid  <= 1'b1;
            end
   ```
   - Vì Block RAM cần **1 chu kỳ clock** để lấy dữ liệu từ `mem[rptr]` đưa ra `rd_q`:
     - Nhịp T: `play_req = 1` → `do_rd = 1` → BRAM đọc `mem[rptr]` vào `rd_q`, `rptr` tăng lên `rptr + 1`, đồng thời nhớ cờ `rd_pending <= 1`.
     - Nhịp T+1: thấy `rd_pending == 1` → chốt `play_sample <= rd_q` và nháy `play_valid <= 1`!
   - Nếu bể rỗng (`fifo_empty == 1`) mà loa vẫn đòi mẫu: xuất `24'd0` để loa im lặng tuyệt đối (không phát tiếng rè/lặp mẫu cũ!).

### Phần 3: Cập nhật `count` thông minh khi vừa ghi vừa đọc cùng 1 nhịp (Dòng 111–117)
```verilog
            if (do_wr) wptr <= wptr + 1'b1;
            if (do_rd) rptr <= rptr + 1'b1;
            case ({do_wr, do_rd})
                2'b10: count <= count + 1'b1;   // Chi ghi -> tang 1
                2'b01: count <= count - 1'b1;   // Chi doc -> giam 1
                default: ;                      // Ca 2 cung xay ra (11) hoac khong (00) -> GIU NGUYEN!
            endcase
```
Hãy ngắm sự tinh tế của `case ({do_wr, do_rd})`: Nếu đúng cùng 1 tích tắc `10 ns` mà UART vừa ghi vào 1 mẫu (`do_wr = 1`) VÀ I2S vừa lấy ra 1 mẫu (`do_rd = 1`), ghép 2 bit thành `2'b11` rơi vào `default:` → `count` **giữ nguyên**, không bị đếm sai!

### Phần 4: Bộ phát xung Credit mỗi 256 mẫu (Dòng 133–140)
```verilog
    reg [CREDIT_SHIFT-1:0] rd_cnt;       // 8 bit: dem 0..255

    assign credit = do_rd & (&rd_cnt);   // Chi bat '1' dung luc doc mau thu 255 -> 256!

    always @(posedge clk) begin
        if (clear) rd_cnt <= 0;
        else if (do_rd) rd_cnt <= rd_cnt + 1'b1;
    end
```
- Ôn lại toán tử `&` (AND thu gọn) ở Bài 01!
- `rd_cnt` là bộ đếm 8 bit (`0..255`). Mỗi khi đọc 1 mẫu (`do_rd = 1`), `rd_cnt` tăng 1.
- Đúng vào mẫu thứ 256 (`rd_cnt == 8'b1111_1111 = 255`), `&rd_cnt` bằng `1` và `do_rd` bằng `1` → **`credit` nháy lên `1` đúng 1 nhịp clock**, và ở nhịp tiếp theo `rd_cnt` tràn tự quay về `0`!

---

## 5. Tự kiểm tra & Câu hỏi giám khảo
1. **FIFO 8192 mẫu ở tần số 48.828 kHz đệm được tối đa bao nhiêu mili-giây âm thanh?**
   > *Trả lời:* $8192 / 48\,828.125 \approx 167.8\text{ ms}$. Đủ lớn để chịu mọi độ trễ tạm thời của Windows/USB mà vẫn đủ nhỏ để không gây trễ phản hồi.
2. **Tại sao khi ấn dừng (Ctrl+C hoặc hủy phát), Python gửi byte `0x7F` (`flush`)?**
   > *Trả lời:* `flush` kéo `clear = 1`, lập tức đặt `wptr = 0, rptr = 0, count = 0, play_sample = 0, rd_cnt = 0` → xóa sạch tối đa 168 ms âm thanh còn tồn trong FIFO để loa im ngay lập tức!

---

## Điều hướng Cây Brainstorm
- [← Bài 06: `uart_rx_demux.v`](06-uart-rx-demux.md) | [↑ Bản đồ Brainstorm](README.md) | [→ Bài 08: `audio_uart_streamer.v` — Bộ phân xử gửi Mic + Credit + Telemetry](08-audio-uart-streamer.md)
