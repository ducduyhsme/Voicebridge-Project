// ============================================================================
// debounce.v - Dong bo 2 flip-flop va chong rung phim/cong tac.
// Mac dinh COUNT_MAX = 1_000_000 (10 ms @ 100 MHz).
// ============================================================================
module debounce #(
    parameter COUNT_MAX = 1_000_000
)(
    input  wire clk,
    input  wire rst,
    input  wire sig_in,
    output reg  sig_out
);

    localparam CW = (COUNT_MAX > 1) ? $clog2(COUNT_MAX + 1) : 1;

    reg [1:0]    sync;
    reg [CW-1:0] cnt;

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

endmodule
