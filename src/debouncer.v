// debouncer: synchronises a push button and only changes the output after the
// input has stayed at the new level for STABLE_CYCLES clock cycles.
// Default 250_000 cycles = 10 ms at 25 MHz.
module debouncer #(
    parameter integer STABLE_CYCLES = 250_000
) (
    input  wire clk,
    input  wire rst,
    input  wire din,
    output reg  dout
);
    reg [1:0] sync;
    reg [$clog2(STABLE_CYCLES+1)-1:0] cnt;

    always @(posedge clk) begin
        sync <= {sync[0], din};
        if (rst) begin
            dout <= 1'b0;
            cnt  <= 0;
        end else if (sync[1] == dout) begin
            cnt <= 0;                       // no change pending
        end else if (cnt == STABLE_CYCLES - 1) begin
            dout <= sync[1];                // stable long enough: accept
            cnt  <= 0;
        end else begin
            cnt <= cnt + 1'b1;
        end
    end
endmodule
