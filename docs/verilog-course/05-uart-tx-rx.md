# Nhánh B · Bài 05: `uart_tx.v` & `uart_rx.v` — Truyền nhận nối tiếp UART 2 Mbaud & FSM đầu tiên

> **File mã nguồn:** [fpga/rtl/uart_tx.v](../../fpga/rtl/uart_tx.v) (58 dòng) & [fpga/rtl/uart_rx.v](../../fpga/rtl/uart_rx.v) (83 dòng)
> **Vị trí trên cây Brainstorm:** `Bài 01 (Gốc rễ)` ──▶ **`Bài 05 (uart_tx + uart_rx)`** ──▶ `Bài 06 (uart_rx_demux.v)` & `Bài 08 (audio_uart_streamer.v)`

---

## 1. Ôn lại kiến thức cũ (liên kết từ Bài 01 & Bài 02)
- **Đồng bộ 2 Flip-Flop (`sync <= {sync[0], rxd}`)** từ Bài 02 `debounce.v` — vì tín hiệu UART từ chip FTDI laptop đi vào FPGA là bất đồng bộ!
- **Tạo xung rộng 1 chu kỳ (`valid <= 1'b0;` rồi ghi đè `valid <= 1'b1;`)** từ Bài 01.
- **`$clog2(CLKS_PER_BIT)`** từ Bài 01 & 02.

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Giao thức UART 8N1 (2 Mbaud):** Không cần dây clock chung — 2 bên chỉ thống nhất trước độ rộng 1 bit (`CLKS_PER_BIT = 50` nhịp = `500 ns`).
2. **Thanh ghi dịch (Shift Register):** Biến 1 byte 8-bit song song thành chuỗi bit nối tiếp (`uart_tx`) và gom ngược chuỗi bit nối tiếp thành byte 8-bit (`uart_rx`).
3. **Máy trạng thái hữu hạn (FSM — Finite State Machine):** Tư duy chia công việc phức tạp thành các bước `S_IDLE → S_START → S_DATA → S_STOP` — nền tảng để đọc toàn bộ các bài 06, 09, 10, 11!
4. **Kỹ thuật lấy mẫu giữa bit (`CLKS_PER_BIT/2`)** để chống nhiễu sườn tín hiệu.

---

## 3. Khung UART 8N1 hoạt động như thế nào?

Chỉ với **1 sợi dây gửi (`RsTx`)** và **1 sợi dây nhận (`RsRx`)**, làm sao laptop và Basys 3 truyền được từng byte 8-bit?
Cả hai quy ước chuẩn **8N1** (8 bit dữ liệu, No parity, 1 Stop bit), truyền **LSB trước** (bit 0 gửi trước, bit 7 gửi sau cùng):

```text
Mức điện áp:
  1 ──┐     ┌────┬────┬────┬────┬────┬────┬────┬────┬──────────
      │START│ b0 │ b1 │ b2 │ b3 │ b4 │ b5 │ b6 │ b7 │ STOP (1)
  0   └─────┴────┴────┴────┴────┴────┴────┴────┴────┘
      |<500ns>| ... tổng cộng 10 bit = 5000 ns = 500 chu kỳ clock!
```

- **Tính số nhịp clock mỗi bit (`CLKS_PER_BIT`):**
  - Clock hệ thống = `100 MHz` (`100.000.000` nhịp/giây).
  - Tốc độ baud = `2 Mbaud` (`2.000.000` bit/giây).
  - `CLKS_PER_BIT = 100.000.000 / 2.000.000 = 50` chu kỳ clock cho 1 bit (`50 × 10 ns = 500 ns`).
  - **1 byte (10 bit: 1 Start + 8 Data + 1 Stop) mất đúng `50 × 10 = 500` chu kỳ clock!** *(Hãy nhớ con số **500 clock/byte** này — bạn sẽ dùng nó để chứng minh toán học không tràn băng thông ở Bài 08!)*

---

## 4. Mổ xẻ Phần A: Bộ phát `fpga/rtl/uart_tx.v` (58 dòng)

### Khai báo & thanh ghi (Dòng 5–23)
```verilog
module uart_tx #(
    parameter CLKS_PER_BIT = 50
)(
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] data,    // byte can gui
    input  wire       start,   // xung 1 chu ky: bat dau gui 'data'
    output reg        tx,      // -> chan RsTx (muc nghi = 1)
    output wire       busy     // 1 khi dang gui
);
    localparam CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    reg [CW-1:0] cnt;      // dem 0..49 cho moi bit
    reg [3:0]    nbits;    // dem 0..9 (10 bit da gui)
    reg [8:0]    shreg;    // 9 bit: {stop=1, data[7:0]}
    reg          active;   // 0 = ranh, 1 = dang truyen

    assign busy = active;
```

### Lõi truyền dịch bit (Dòng 25–56)
```verilog
    always @(posedge clk) begin
        if (rst) begin
            tx     <= 1'b1;      // Duong UART luc nghi LUON o muc 1!
            active <= 1'b0;
            cnt    <= 0;
            nbits  <= 4'd0;
            shreg  <= 9'h1FF;
        end else if (!active) begin
            tx <= 1'b1;
            if (start) begin
                shreg  <= {1'b1, data};  // Nap {Stop=1, b7..b0}
                tx     <= 1'b0;          // Phat ngay START bit = 0!
                cnt    <= 0;
                nbits  <= 4'd0;
                active <= 1'b1;
            end
        end else begin
            if (cnt == CLKS_PER_BIT - 1) begin
                cnt   <= 0;
                nbits <= nbits + 4'd1;
                if (nbits == 4'd9) begin // stop bit vua giu du 50 clk -> xong!
                    active <= 1'b0;
                    tx     <= 1'b1;
                end else begin
                    tx    <= shreg[0];               // Day bit thap nhat ra day tx
                    shreg <= {1'b1, shreg[8:1]};     // Dich phai 1 bit, nhet '1' vao dau
                end
            end else begin
                cnt <= cnt + 1'b1;
            end
        end
    end
```

**Đỉnh cao gọn gàng ở 2 dòng `shreg <= {1'b1, data};` và `shreg <= {1'b1, shreg[8:1]};`:**
- Lúc `start = 1`: `tx` hạ xuống `0` (Start bit), đồng thời nạp 9 bit `{1, b7, b6, b5, b4, b3, b2, b1, b0}` vào `shreg`.
- Sau `50` clock (`nbits = 0`): đưa `shreg[0]` (`b0`) ra `tx`, dịch phải `shreg` → bây giờ `shreg[0]` là `b1`.
- Lặp lại cho tới `nbits = 8`: lúc này `shreg[0]` chính là bit **`1` (Stop bit)** ta đã cài sẵn ở vị trí số 8! Không cần viết riêng trạng thái `S_STOP`!
- Sau `50` clock của Stop bit (`nbits = 9`): hạ `active <= 1'b0` (`busy = 0`), báo cho cấp trên (`audio_uart_streamer` ở Bài 08) biết đã sẵn sàng gửi byte tiếp theo!

---

## 5. Mổ xẻ Phần B: Bộ nhận `fpga/rtl/uart_rx.v` (83 dòng) — Máy trạng thái FSM đầu tiên!

Thu khó hơn phát vì **bên nhận không biết chính xác khi nào byte sẽ tới**, nên phải dùng **FSM 4 trạng thái** (`Dòng 14–17`):

```verilog
    localparam S_IDLE  = 2'd0,   // Cho day rxd rot tu 1 xuong 0 (Start bit)
               S_START = 2'd1,   // Doi nua bit (25 clk) de xac nhan khong phai nhieu
               S_DATA  = 2'd2,   // Lay mau 8 bit du lieu, moi bit cach nhau 50 clk
               S_STOP  = 2'd3;   // Kiem tra Stop bit == 1 roi xuat xung valid
```

### Đồng bộ 2-FF (ôn lại Bài 02!) + Vòng lặp FSM (Dòng 27–81)
```verilog
    wire r = sync[1];            // Tin hieu rxd an toan sau 2 Flip-Flop
```
- **Lưu ý lúc Reset (`Dòng 30`):** `sync <= 2'b11;` (khởi tạo là `11`, KHÔNG phải `00` như `debounce`!) vì đường UART lúc rảnh luôn ở mức `1` — nếu khởi tạo `00`, bộ thu sẽ tưởng nhầm có Start bit giả ngay lúc vừa bật máy!
- **`S_IDLE` (`Dòng 41–44`):** Khi thấy `!r` (dây vừa tụt xuống `0`), chuyển ngay sang `S_START`.
- **`S_START` (`Dòng 46–52`):**
  ```verilog
  if (cnt == CLKS_PER_BIT/2 - 1) begin     // Doi dung 25 clk = GIUA Start bit!
      cnt  <= 0;
      bitn <= 3'd0;
      state <= r ? S_IDLE : S_DATA;        // Neu da nhay len 1 lai -> nhieu! Bo qua!
  end
  ```
  **Bí quyết vàng của UART RX:** Đứng ở **chính giữa** Start bit (`250 ns`), rồi từ đó trở đi cứ cộng thêm đúng `50` clock (`500 ns`), mọi điểm lấy mẫu đều rơi **chính giữa** từng bit `b0, b1, ..., b7, STOP` — nơi điện áp ổn định nhất, tránh xa mọi sườn nhiễu hay sai lệch tần số ±2% giữa laptop và FPGA!
- **`S_DATA` (`Dòng 54–62`):**
  ```verilog
  shreg <= {r, shreg[7:1]};   // Nhet bit moi vao bit 7, day cac bit cu sang phai!
  ```
  Vì bit đến trước là `b0` (LSB), sau 8 lần đẩy sang phải, `b0` sẽ nằm đúng ở `shreg[0]`, còn `b7` đến sau cùng nằm đúng ở `shreg[7]`! Đủ 8 bit (`bitn == 3'd7`) thì sang `S_STOP`.
- **`S_STOP` (`Dòng 64–73`):**
  - Chờ 50 clock đến giữa Stop bit.
  - Chỉ khi `if (r)` (Stop bit đúng là `1` — không bị Framing Error) mới chốt `data <= shreg;` và bật xung **`valid <= 1'b1;`** trong đúng 1 chu kỳ clock!

---

## 6. Tự kiểm tra & Câu hỏi giám khảo
1. **Tại sao `uart_rx.v` khởi tạo `sync <= 2'b11` khi reset, còn `debounce.v` khởi tạo `2'b00`?**
   > *Trả lời:* Nút bấm trên Basys 3 lúc chưa ấn ở mức `0`, còn đường UART lúc rảnh ở mức `1`. Khởi tạo `2'b11` tránh việc `uart_rx` nhận nhầm Start bit giả ngay sau khi thả reset.
2. **Tại sao `S_START` đếm tới `CLKS_PER_BIT/2 - 1` (24) thay vì `CLKS_PER_BIT - 1` (49)?**
   > *Trả lời:* Để dời mốc lấy mẫu vào chính giữa bit (250 ns sau cạnh xuống Start bit). Nhờ đó vừa lọc được xung nhiễu ngắn (glitch), vừa căn chuẩn giữa các bit dữ liệu tiếp theo.

---

## Điều hướng Cây Brainstorm
- [← Bài 01: Gốc rễ Verilog](01-goc-re-verilog.md) | [↑ Bản đồ Brainstorm](README.md)
- **Đi tiếp Nhánh B (chiều nhận từ Laptop):** [→ Bài 06: `uart_rx_demux.v` — Tách gói tin Audio/LCD/Status](06-uart-rx-demux.md)
- **Hoặc đi nhánh gửi lên Laptop (sau khi học Bài 07):** [→ Bài 08: `audio_uart_streamer.v`](08-audio-uart-streamer.md)
