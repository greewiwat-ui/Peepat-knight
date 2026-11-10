// seg7_driver: shows 8 hex/BCD digits on the multiplexed 7-segment display.
// Each digit is lit for 2^15 clocks (1.3 ms at 25 MHz) -> ~95 Hz refresh.
// Segments and anodes on the Nexys A7 are active low.
//   digits[31:16] -> left four digits (AN7..AN4)  = score
//   digits[15:0]  -> right four digits (AN3..AN0) = room number
module seg7_driver (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] digits,
    output reg  [6:0]  seg,      // {CG, CF, CE, CD, CC, CB, CA}
    output wire        dp,
    output reg  [7:0]  an
);
    reg [17:0] cnt;
    always @(posedge clk) cnt <= rst ? 18'd0 : cnt + 1'b1;

    wire [2:0] sel = cnt[17:15];
    wire [3:0] d   = digits[4*sel +: 4];

    always @* begin
        an      = 8'hFF;
        an[sel] = 1'b0;
        case (d)                        //   gfedcba (1 = on), inverted below
            4'h0: seg = ~7'b0111111;
            4'h1: seg = ~7'b0000110;
            4'h2: seg = ~7'b1011011;
            4'h3: seg = ~7'b1001111;
            4'h4: seg = ~7'b1100110;
            4'h5: seg = ~7'b1101101;
            4'h6: seg = ~7'b1111101;
            4'h7: seg = ~7'b0000111;
            4'h8: seg = ~7'b1111111;
            4'h9: seg = ~7'b1101111;
            4'hA: seg = ~7'b1110111;
            4'hB: seg = ~7'b1111100;
            4'hC: seg = ~7'b0111001;
            4'hD: seg = ~7'b1011110;
            4'hE: seg = ~7'b1111001;
            default: seg = ~7'b1110001; // F
        endcase
    end
    assign dp = ~(sel == 3'd4);         // dot separates score and room
endmodule
