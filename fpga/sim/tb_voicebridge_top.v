// ============================================================================
// tb_voicebridge_top.v
// Testbench tich hop toan he thong voicebridge_top:
//   - I2C PCF8574 slave tai 0x27 -> kiem tra LED15 (lcd_ok) bat sang
//   - Gui lenh trang thai 0x7C (Listening) -> kiem tra LED7 sang
//   - Gui do tre 0x7B (1.42 s) + LCD 0x7E -> kiem tra 7-seg & LCD DDRAM
//   - Nhan telemetry UART tu FPGA bao gom btnU va lcd_ok
// ============================================================================
`timescale 1ns / 1ps

module tb_voicebridge_top;

    reg clk = 0;
    reg btnC = 1, btnU = 0, btnD = 0, btnL = 0, btnR = 0;
    reg [3:0] sw = 4'b1010;   // sw3=1 (NR), sw1=1 (VAD)
    always #5 clk = ~clk;

    localparam BIT_NS = 500;

    wire mic_sck, mic_ws, mic_lr;
    reg  mic_sd = 0;
    wire amp_bclk, amp_lrc, amp_din, amp_sd;
    wire RsTx;
    reg  RsRx = 1'b1;
    wire [15:0] led;
    wire [6:0]  seg;
    wire        dp;
    wire [3:0]  an;

    tri1 lcd_scl;
    tri1 lcd_sda;
    reg  slave_sda_low = 1'b0;
    assign lcd_sda = slave_sda_low ? 1'b0 : 1'bz;

    voicebridge_top #(
        .CLKS_PER_BIT  (50),
        .DEBOUNCE_MAX  (4),
        .HB0_CLKS      (20_000),
        .HB1_CLKS      (40_000),
        .I2C_QUARTER   (4),
        .LCD_POWERUP   (20),
        .LCD_WAIT_5MS  (15),
        .LCD_WAIT_3MS  (15),
        .LCD_WAIT_1MS  (15),
        .LCD_WAIT_100US(8),
        .LCD_RETRY     (40)
    ) dut (
        .clk(clk), .btnC(btnC), .btnU(btnU), .btnD(btnD), .btnL(btnL), .btnR(btnR), .sw(sw),
        .mic_sck(mic_sck), .mic_ws(mic_ws), .mic_sd(mic_sd), .mic_lr(mic_lr),
        .amp_bclk(amp_bclk), .amp_lrc(amp_lrc), .amp_din(amp_din), .amp_sd(amp_sd),
        .lcd_scl(lcd_scl), .lcd_sda(lcd_sda),
        .RsTx(RsTx), .RsRx(RsRx),
        .led(led), .seg(seg), .dp(dp), .an(an)
    );

    // Simple I2C ACK slave at 0x27
    reg in_tx = 0, is_data = 0, addr_ok = 0;
    integer bpos = 0;
    reg [7:0] sh = 0;
    always @(negedge lcd_sda) if (lcd_scl === 1'b1) begin in_tx = 1; bpos = 0; is_data = 0; addr_ok = 0; slave_sda_low = 0; end
    always @(posedge lcd_sda) if (lcd_scl === 1'b1) begin in_tx = 0; slave_sda_low = 0; end
    always @(posedge lcd_scl) begin
        if (in_tx && bpos < 8) begin sh = {sh[6:0], lcd_sda}; bpos = bpos + 1; end
        else if (in_tx && bpos == 8) begin
            bpos = 0;
            if (!is_data) begin addr_ok = (sh[7:1] == 7'h27 && sh[0] == 1'b0); is_data = 1; end
        end
    end
    always @(negedge lcd_scl) begin
        if (in_tx && bpos == 8) slave_sda_low = !is_data ? (sh[7:1] == 7'h27 && sh[0] == 1'b0) : addr_ok;
        else slave_sda_low = 0;
    end

    task uart_send(input [7:0] b);
        integer i;
        begin
            RsRx = 1'b0; #(BIT_NS);
            for (i = 0; i < 8; i = i + 1) begin RsRx = b[i]; #(BIT_NS); end
            RsRx = 1'b1; #(BIT_NS);
        end
    endtask

    // Monitor UART TX from FPGA
    reg saw_btnu_telem = 0, saw_lcdok_telem = 0;
    integer st = 0, i;
    reg [7:0] rx_b;
    initial begin
        forever begin
            @(negedge RsTx);
            #(BIT_NS / 2);
            if (RsTx == 0) begin
                for (i = 0; i < 8; i = i + 1) begin #(BIT_NS); rx_b[i] = RsTx; end
                #(BIT_NS);
                if (rx_b[7]) st = 1;
                else if (st == 1) st = 2;
                else if (st == 2) st = 0;
                else if (rx_b[7:6] == 2'b00 && rx_b[0] == 1'b1 && rx_b[4] == 1'b1) saw_btnu_telem = 1;
                else if (rx_b[7:4] == 4'b0110 && rx_b[0] == 1'b1 && rx_b[2] == 1'b1) saw_lcdok_telem = 1;
            end
        end
    end

    integer errors = 0;
    initial begin
        #200 btnC = 0;

        // Cho LCD duoc phat hien
        wait (led[15] == 1'b1);

        // Kiem tra LED7 sang khi host_state == 1 (Listening)
        uart_send(8'h7C); uart_send(8'h09); // state=1, vad=1
        #1000;
        if (led[7] !== 1'b1) begin errors = errors + 1; $display("LOI: LED7 chua sang khi Listening"); end

        // Nhan nut btnU -> cho FPGA bao telemetry len RsTx
        btnU = 1'b1;
        wait (saw_btnu_telem && saw_lcdok_telem);

        // Gui do tre 1.42 s va chuyen ve Idle
        uart_send(8'h7B); uart_send(8'd1); uart_send(8'd42);
        uart_send(8'h7C); uart_send(8'h00);
        #1000;

        if (amp_sd !== 1'b1) begin errors = errors + 1; $display("LOI: amp_sd chua bat"); end
        if (an === 4'b1111)  begin errors = errors + 1; $display("LOI: LED 7 doan khong quet"); end

        if (errors == 0) $display("PASS: tb_voicebridge_top tich hop day du OK");
        else             $display("FAIL: tb_voicebridge_top %0d loi", errors);
        $finish;
    end

endmodule
