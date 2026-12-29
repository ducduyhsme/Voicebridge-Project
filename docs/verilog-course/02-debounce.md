# Nhánh A · Bài 02: `debounce.v` — Đồng bộ 2 Flip-Flop & Chống rung nút bấm

> **File mã nguồn:** [fpga/rtl/debounce.v](../../fpga/rtl/debounce.v) (37 dòng — file ngắn & dễ nhất dự án!)
> **Vị trí trên cây Brainstorm:** `Bài 01 (Gốc rễ)` ──▶ **`Bài 02 (debounce.v)`** ──▶ `Bài 03 (vu_meter.v)`

---

## 1. Ôn lại kiến thức cũ từ Bài 01 (dùng trong bài này)
- `module #(parameter ...)`: Truyền tham số cấu hình trước khi tổng hợp.
- `$clog2(...)`: Tự tính số bit cho bộ đếm.
- `always @(posedge clk)` và `<=`: Cập nhật các Flip-Flop đồng thời ở mỗi sườn lên 100 MHz (`10 ns`/nhịp).
- Phép ghép bit `{sync[0], sig_in}`: Nhồi bit mới vào thanh ghi dịch 2 bit.

## 2. Kiến thức mới bạn sẽ học được ở bài này
1. **Metastability** và mạch **Đồng bộ 2 Flip-Flop (2-FF Synchronizer)** — kỹ thuật bắt buộc cho mọi tín hiệu đi từ thế giới bên ngoài vào FPGA.
2. **Hiện tượng rung phím cơ học (Switch Bouncing)** và cách lọc sạch bằng bộ đếm ổn định thời gian.
3. Cách tái sử dụng **1 module cho 8 nút/công tắc khác nhau** (`btnU/D/L/R`, `sw[0..3]`).

---

## 3. Vấn đề ngoài đời thực: Tại sao không đọc thẳng chân nút bấm `btnU`?

Có **2 "cạm bẫy vật lý"** khi nối nút bấm cơ học trên Basys 3 vào mạch 100 MHz:

1. **Rung tiếp điểm (Bouncing):** Khi ngón tay bạn ấn `BTNU` 1 lần, lá đồng bên trong nút không dính chặt ngay mà **nảy lạch cạch** `0 → 1 → 0 → 1 → 0 → 1` hàng chục lần trong khoảng **2–5 mili-giây**! Nếu không lọc, FPGA chạy 100 MHz sẽ tưởng bạn bấm `BTND` (bật/tắt ghi âm) 15 lần liên tiếp trong chớp mắt!
2. **Metastability (Trạng thái lấp lửng):** Bạn bấm nút vào lúc bất kỳ, không bao giờ trùng khít với nhịp `clk` 100 MHz. Nếu điện áp đang chuyển giữa chừng (`~1.6V`, không ra `0` cũng chẳng ra `1`) đúng ngay tích tắc sườn lên `clk`, Flip-Flop đầu tiên có thể bị "treo lơ lửng" mất vài nanô-giây. Cho tín hiệu đi qua **2 Flip-Flop nối tiếp (`sync[0]` rồi `sync[1]`)** sẽ cho Flip-Flop thứ nhất đủ `10 ns` để ổn định hẳn về `0` hoặc `1` trước khi mạch chính đọc `sync[1]`.

**Giải pháp của `debounce.v`:**
> "Muốn đổi đầu ra `sig_out`, tín hiệu sau đồng bộ `sync[1]` phải giữ **im lìm không đổi** trong suốt **10 ms liên tục** (`1.000.000` nhịp clock). Chỉ cần nảy ngược lại 1 nhịp thôi là đếm lại từ đầu!"

---

## 4. Mổ xẻ từng dòng code trong `fpga/rtl/debounce.v`

### Phần 1: Khai báo cổng & tham số (Dòng 5–13)
```verilog
module debounce #(
    parameter COUNT_MAX = 1_000_000
)(
    input  wire clk,
    input  wire rst,
    input  wire sig_in,
    output reg  sig_out
);
```
- `COUNT_MAX = 1_000_000`: Ở `100 MHz`, `1.000.000 × 10 ns = 10.000.000 ns = 10 ms`. Con số 10 ms dài hơn mọi nhiễu rung phím (2–5 ms) nhưng ngắn hơn rất nhiều so với cảm nhận con người (bấm tay mất 100–200 ms), nên bấm rất nhạy mà không bao giờ bị đúp lệnh!
- Khi chạy mô phỏng testbench (`tb_voicebridge_top.v`), ta ghi đè `COUNT_MAX = 4` để mô phỏng xong trong vài micro-giây thay vì đợi 10 ms thật.
- `sig_in`: Tín hiệu thô từ nút bấm / công tắc ngoài bo.
- `sig_out`: Tín hiệu đã lọc sạch bóng nhiễu.

### Phần 2: Tính độ rộng bộ đếm & khai báo thanh ghi nội bộ (Dòng 15–18)
```verilog
    localparam CW = (COUNT_MAX > 1) ? $clog2(COUNT_MAX + 1) : 1;

    reg [1:0]    sync;
    reg [CW-1:0] cnt;
```
- `CW`: Với `COUNT_MAX = 1_000_000`, `$clog2(1_000_001) = 20` bit (vì $2^{19} = 524\,288 < 1\,000\,000 < 1\,048\,576 = 2^{20}$). Vậy `cnt` là `reg [19:0]`.
- `reg [1:0] sync`: Chính là **2 Flip-Flop đồng bộ** (`sync[0]` là tầng 1, `sync[1]` là tầng 2 an toàn).

### Phần 3: Lõi mạch đồng bộ + bộ đếm lọc rung (Dòng 20–35)
```verilog
    always @(posedge clk) begin
        if (rst) begin
            sync    <= 2'b00;
            cnt     <= 0;
            sig_out <= 1'b0;
        end else begin
            sync <= {sync[0], sig_in};
            if (sync[1] == sig_out) begin
                cnt <= 0;
            end else if (cnt == COUNT_MAX - 1) begin
                sig_out <= sync[1];
                cnt     <= 0;
            end else begin
                cnt <= cnt + 1'b1;
            end
        end
    end
```

Hãy chạy tay từng nhịp clock để thấy nó hoạt động thông minh thế nào (giả sử `COUNT_MAX = 4`, ban đầu `sig_out = 0`):

| Nhịp clock | `sig_in` (ngoài bo) | `sync` (sau nhịp) | `sync[1]` (đang so) | `cnt` (sau nhịp) | `sig_out` | Diễn giải |
|---|---|---|---|---|---|---|
| 0 | `1` (vừa bấm) | `2'b01` | `0` | `0` | `0` | `sig_in` vào tầng 1 `sync[0]` |
| 1 | `1` | `2'b11` | `0`→`1` | `0` | `0` | `sync[0]` cũ (`1`) đẩy sang `sync[1]` |
| 2 | `0` (**nảy rung!**) | `2'b10` | `1` (`!= 0`) | `1` | `0` | Khác `sig_out` → bắt đầu đếm `cnt = 1` |
| 3 | `1` | `2'b01` | `0` (`== 0`) | **`0`** | `0` | Do nảy rung, `sync[1]` rớt về `0` → **reset `cnt = 0` ngay!** |
| 4 | `1` (ổn định) | `2'b11` | `1` (`!= 0`) | `1` | `0` | Đếm lại từ 1 |
| 5 | `1` | `2'b11` | `1` (`!= 0`) | `2` | `0` | Giữ yên → `cnt = 2` |
| 6 | `1` | `2'b11` | `1` (`!= 0`) | `3` | `0` | Giữ yên → `cnt = 3` (`== COUNT_MAX - 1`) |
| 7 | `1` | `2'b11` | `1` (`!= 0`) | `0` | **`1`** | Đủ `COUNT_MAX` nhịp ổn định → **chốt `sig_out <= 1`!** |

> **Chú ý cực hay:** Bộ lọc này hoạt động đối xứng cho **cả lúc bấm (`0 → 1`) lẫn lúc nhả nút (`1 → 0`)** vì điều kiện chỉ hỏi `sync[1] == sig_out`!

---

## 5. Khối này nối đi đâu trong dự án?
Trong `voicebridge_top.v` (Bài 12), ta tạo **8 bản sao** của `debounce`:
- `btnU_db`, `btnD_db`, `btnL_db`, `btnR_db` (4 nút điều khiển)
- `sw0_db`, `sw1_db`, `sw2_db`, `sw3_db` (4 công tắc gạt)

Và mẫu **đồng bộ 2-FF `sync <= {sync[0], in};`** bạn vừa học ở đây sẽ **tái xuất hiện** trong:
- `uart_rx.v` (Bài 05) cho chân `rxd`
- `i2s_master.v` (Bài 09) cho chân `i2s_sd` từ micro
- `i2c_master.v` (Bài 10) cho chân `sda_in` từ LCD!

---

## 6. Tự kiểm tra & Câu hỏi giám khảo
1. **Tại sao có tới 2 bit `sync` (`sync[1:0]`) mà không dùng 1 bit?**
   > *Trả lời:* Tầng 1 (`sync[0]`) hứng tín hiệu bất đồng bộ từ bên ngoài và có thể bị metastability; tầng 2 (`sync[1]`) đọc lại sau 1 chu kỳ 10 ns khi tầng 1 đã ổn định, tránh lan lỗi vào mạch logic phía sau.
2. **Nếu muốn tăng thời gian chống rung lên 20 ms ở clock 100 MHz thì đặt `COUNT_MAX` bằng bao nhiêu?**
   > *Trả lời:* $20\text{ ms} / 10\text{ ns} = 2\,000\,000$. Khi đó `CW` tự động tăng lên `$clog2(2_000_001) = 21` bit mà không cần sửa 1 dòng logic nào!

---

## Điều hướng Cây Brainstorm
- [← Bài 01: Gốc rễ Verilog](01-goc-re-verilog.md) | [↑ Bản đồ Brainstorm](README.md) | [→ Bài 03: `vu_meter.v` — Thanh LED đo âm lượng](03-vu-meter.md)
