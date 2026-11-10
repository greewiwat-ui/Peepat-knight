// lfsr: 16-bit Galois LFSR (taps 16,14,13,11 -> polynomial 0xB400),
// maximal length 65535. It runs every clock, so the value seen when the
// player presses START depends on human timing -> every run is different.
module lfsr (
    input  wire        clk,
    input  wire        rst,
    output reg  [15:0] q
);
    always @(posedge clk) begin
        if (rst)
            q <= 16'hACE1;                       // any non-zero seed
        else
            q <= q[0] ? ((q >> 1) ^ 16'hB400) : (q >> 1);
    end
endmodule
