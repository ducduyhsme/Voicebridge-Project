// ============================================================================
// tb_audio_uart_streamer.v
// Kiem tra gui mau mic 48.8 kHz + credit 0x4B + telemetry btn_sw (0x00..0x3F)
// + telemetry hw_status (0x60..0x6F). Khong mat mau, overflow == 0.
// ============================================================================
`timescale 1ns / 1ps

module tb_audio_uart_streamer;

    reg clk = 0;
    reg rst = 1;
    always #5 clk = ~clk;

    localparam BIT_NS    = 500;
    localparam N_SAMPLES = 40;

    reg  [23:0] sample = 0;
    reg         sample_valid = 0;
    reg         credit_req = 0;
    reg  [5:0]  btn_sw_state = 6'b000001;
    reg  [3:0]  hw_status    = 4'b0101;
    wire        txd, overflow;

    audio_uart_streamer #(
        .CLKS_PER_BIT(50),
        .HB0_CLKS    (100_000),
        .HB1_CLKS    (200_000)
    ) dut (
        .clk(clk), .rst(rst),
        .sample(sample), .sample_valid(sample_valid),
        .credit_req(credit_req),
        .btn_sw_state(btn_sw_state),
        .hw_status(hw_status),
        .uart_txd(txd), .overflow(overflow)
    );

    function [23:0] pattern(input integer n);
        pattern = (n * 24'h01F3A7) ^ 24'hA5A5A5;
    endfunction

    integer n_sent = 0, n_credit_sent = 0;
    initial begin
        #200 rst = 0;
        repeat (100) @(posedge clk);
        while (n_sent < N_SAMPLES) begin
            if (n_sent == 12) btn_sw_state <= 6'b101010;
            if (n_sent == 20) hw_status    <= 4'b0111;
            sample       <= pattern(n_sent);
            sample_valid <= 1'b1;
            if (n_sent % 3 == 1) begin
                credit_req    <= 1'b1;
                n_credit_sent = n_credit_sent + 1;
            end
            @(posedge clk);
            sample_valid <= 1'b0;
            credit_req   <= 1'b0;
            n_sent = n_sent + 1;
            repeat (2047) @(posedge clk);
        end
    end

    integer st = 0, n_rx = 0, n_credit_rx = 0, n_telem0 = 0, n_telem1 = 0, errors = 0, i;
    reg [7:0]  b;
    reg [6:0]  b0, b1;
    reg [23:0] expv;
    reg [5:0]  last_btn = 0;
    reg [3:0]  last_hw  = 0;

    initial begin
        forever begin
            @(negedge txd);
            #(BIT_NS / 2);
            if (txd == 0) begin
                for (i = 0; i < 8; i = i + 1) begin #(BIT_NS); b[i] = txd; end
                #(BIT_NS);
                if (txd != 1) begin errors = errors + 1; $display("LOI stop bit"); end
                if (b[7]) begin
                    if (st != 0) begin errors = errors + 1; $display("LOI: goi bi cat ngang"); end
                    b0 = b[6:0]; st = 1;
                end else if (st == 1) begin
                    b1 = b[6:0]; st = 2;
                end else if (st == 2) begin
                    expv = pattern(n_rx);
                    if ({b0, b1, b[6:0]} !== expv[23:3]) begin
                        errors = errors + 1;
                        $display("LOI mau %0d: %h mong doi %h", n_rx, {b0, b1, b[6:0]}, expv[23:3]);
                    end
                    n_rx = n_rx + 1;
                    st   = 0;
                end else if (b == 8'h4B) begin
                    n_credit_rx = n_credit_rx + 1;
                end else if (b[7:6] == 2'b00) begin
                    last_btn = b[5:0];
                    n_telem0 = n_telem0 + 1;
                end else if (b[7:4] == 4'b0110) begin
                    last_hw  = b[3:0];
                    n_telem1 = n_telem1 + 1;
                end else begin
                    errors = errors + 1;
                    $display("LOI byte la %h", b);
                end
            end
        end
    end

    initial begin
        wait (n_sent == N_SAMPLES);
        repeat (12000) @(posedge clk);
        if (n_rx != N_SAMPLES)            begin errors = errors + 1; $display("LOI: %0d/%0d mau", n_rx, N_SAMPLES); end
        if (n_credit_rx != n_credit_sent) begin errors = errors + 1; $display("LOI: %0d/%0d credit", n_credit_rx, n_credit_sent); end
        if (n_telem0 < 2 || last_btn !== 6'b101010) begin errors = errors + 1; $display("LOI telem0: n=%0d last=%b", n_telem0, last_btn); end
        if (n_telem1 < 2 || last_hw  !== 4'b0111)   begin errors = errors + 1; $display("LOI telem1: n=%0d last=%b", n_telem1, last_hw); end
        if (overflow) begin errors = errors + 1; $display("LOI: overflow"); end

        if (errors == 0)
            $display("PASS: tb_audio_uart_streamer (%0d mau, %0d credit, %0d telem0, %0d telem1)",
                     n_rx, n_credit_rx, n_telem0, n_telem1);
        else
            $display("FAIL: tb_audio_uart_streamer %0d loi", errors);
        $finish;
    end

endmodule
