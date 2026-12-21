// ============================================================================
// tb_audio_player.v
// Kiem tra audio_player + uart_rx_demux:
//   1) Flush (0x7F), 4 mau 24-bit xen byte rac/mo coi, FIFO empty, credit
//   2) Lenh LCD 0x7E + 32 ky tu -> kiem tra lcd_commit & noi dung
//   3) Lenh trang thai 0x7C va do tre 0x7B
//   4) Byte am thanh (bit7=1) chen ngang giua goi LCD -> tu dong bo ngay
// ============================================================================
`timescale 1ns / 1ps

module tb_audio_player;

    reg clk = 0;
    reg rst = 1;
    always #5 clk = ~clk;

    localparam BIT_NS = 500;   // 2 Mbaud

    reg         rxd = 1'b1;
    reg         play_req = 1'b0;
    wire        credit;
    wire [23:0] play_sample;
    wire        play_valid, fifo_empty, overflow;
    wire        lcd_wr_en, lcd_commit;
    wire [4:0]  lcd_wr_addr;
    wire [7:0]  lcd_wr_data;
    wire [2:0]  host_state;
    wire        host_vad_active, host_dir_en2vi;
    wire [6:0]  lat_sec, lat_csec;
    wire        lat_valid;

    audio_player #(
        .CLKS_PER_BIT(50), .ADDR_W(4), .CREDIT_SHIFT(1)
    ) dut (
        .clk(clk), .rst(rst), .enable(1'b1),
        .uart_rxd(rxd), .credit(credit),
        .play_req(play_req), .play_sample(play_sample), .play_valid(play_valid),
        .fifo_empty(fifo_empty), .overflow(overflow),
        .lcd_wr_en(lcd_wr_en), .lcd_wr_addr(lcd_wr_addr),
        .lcd_wr_data(lcd_wr_data), .lcd_commit(lcd_commit),
        .host_state(host_state), .host_vad_active(host_vad_active),
        .host_dir_en2vi(host_dir_en2vi),
        .lat_sec(lat_sec), .lat_csec(lat_csec), .lat_valid(lat_valid)
    );

    task uart_send(input [7:0] b);
        integer i;
        begin
            rxd = 1'b0; #(BIT_NS);
            for (i = 0; i < 8; i = i + 1) begin rxd = b[i]; #(BIT_NS); end
            rxd = 1'b1; #(BIT_NS);
        end
    endtask

    task send_sample(input [23:0] s);
        begin
            uart_send({1'b1, s[23:17]});
            uart_send({1'b0, s[16:10]});
            uart_send({1'b0, s[9:3]});
        end
    endtask

    task pull(output [23:0] got);
        begin
            @(posedge clk) play_req <= 1'b1;
            @(posedge clk) play_req <= 1'b0;
            wait (play_valid);
            got = play_sample;
            @(posedge clk);
        end
    endtask

    integer credits = 0, errors = 0, commits = 0, i;
    reg [7:0] captured_lcd [0:31];
    always @(posedge clk) begin
        if (credit) credits <= credits + 1;
        if (lcd_wr_en) captured_lcd[lcd_wr_addr] <= lcd_wr_data;
        if (lcd_commit) commits <= commits + 1;
    end

    localparam [23:0] S0 = 24'h123450,
                      S1 = 24'hF0A5C8,
                      S2 = 24'h000080,
                      S3 = 24'h7FFFF8,
                      S4 = 24'h445560;

    localparam [255:0] TEST_MSG = "VoiceBridge TestHello Judge 2026";
    reg [23:0] got;

    initial begin
        for (i = 0; i < 32; i = i + 1) captured_lcd[i] = 8'h20;
        #200 rst = 0;
        #200;

        // 1) Audio + flush + orphan/garbage
        uart_send(8'h7F);
        send_sample(S0);
        uart_send(8'h85);       // byte dau mo coi -> bi thay the boi S1
        send_sample(S1);
        uart_send(8'h33);       // byte rac don le
        send_sample(S2);
        send_sample(S3);
        #2000;

        pull(got); if (got !== S0) begin errors = errors + 1; $display("LOI mau 0: %h", got); end
        pull(got); if (got !== S1) begin errors = errors + 1; $display("LOI mau 1: %h", got); end
        pull(got); if (got !== S2) begin errors = errors + 1; $display("LOI mau 2: %h", got); end
        pull(got); if (got !== S3) begin errors = errors + 1; $display("LOI mau 3: %h", got); end
        pull(got); if (got !== 24'd0) begin errors = errors + 1; $display("LOI khi FIFO rong: %h", got); end
        if (!fifo_empty) begin errors = errors + 1; $display("LOI: FIFO chua rong"); end

        // 2) LCD frame 32 ky tu
        uart_send(8'h7E);
        for (i = 0; i < 32; i = i + 1)
            uart_send(TEST_MSG[(31 - i)*8 +: 8]);
        #2000;
        if (commits != 1) begin errors = errors + 1; $display("LOI lcd_commit=%0d (mong doi 1)", commits); end
        for (i = 0; i < 32; i = i + 1) begin
            if (captured_lcd[i] !== TEST_MSG[(31 - i)*8 +: 8]) begin
                errors = errors + 1;
                $display("LOI lcd[%0d]=%c mong doi %c", i, captured_lcd[i], TEST_MSG[(31 - i)*8 +: 8]);
            end
        end

        // 3) Status 0x7C (state=3 Playing, vad=1, dir_en2vi=1 -> 0x1B)
        uart_send(8'h7C);
        uart_send(8'h1B);
        #1000;
        if (host_state !== 3'd3 || !host_vad_active || !host_dir_en2vi) begin
            errors = errors + 1;
            $display("LOI status: state=%0d vad=%b dir=%b", host_state, host_vad_active, host_dir_en2vi);
        end

        // 4) Latency 0x7B (2.45 s)
        uart_send(8'h7B);
        uart_send(8'd2);
        uart_send(8'd45);
        #1000;
        if (!lat_valid || lat_sec !== 7'd2 || lat_csec !== 7'd45) begin
            errors = errors + 1;
            $display("LOI lat: valid=%b %0d.%02d", lat_valid, lat_sec, lat_csec);
        end

        // 5) Audio chen ngang giua goi LCD -> khong duoc commit, mau S4 phai dung
        uart_send(8'h7E);
        uart_send("A");
        uart_send("B");
        send_sample(S4);
        #2000;
        if (commits != 1) begin errors = errors + 1; $display("LOI: LCD bi commit sai khi bi cat ngang"); end
        pull(got);
        if (got !== S4) begin errors = errors + 1; $display("LOI mau S4 sau resync: %h", got); end

        #10000;
        if (credits != 2) begin errors = errors + 1; $display("LOI: %0d credit (mong doi 2)", credits); end
        if (overflow)     begin errors = errors + 1; $display("LOI: FIFO overflow"); end

        if (errors == 0) $display("PASS: tb_audio_player (audio + credit + LCD + status + latency + resync)");
        else             $display("FAIL: tb_audio_player %0d loi", errors);
        $finish;
    end

endmodule
