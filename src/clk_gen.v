// clk_gen: 100 MHz board clock -> 25 MHz system / pixel clock.
// The whole design runs on this one clock (one pixel per cycle).
// Uses the Artix-7 MMCME2_BASE primitive directly, so no Vivado IP is needed.
//   VCO = 100 MHz * 10 = 1000 MHz, CLKOUT0 = 1000 / 40 = 25 MHz
// In simulation (`define SIM) the input clock is passed straight through.
module clk_gen (
    input  wire clk100,
    input  wire rst_n_in,   // CPU_RESETN (active low)
    output wire clk,        // 25 MHz
    output reg  rst         // synchronous, active-high reset
);
`ifdef SIM
    assign clk = clk100;
    wire locked = 1'b1;
`else
    wire clkfb, clk25_unbuf, locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD   (10.0),
        .CLKFBOUT_MULT_F (10.0),
        .DIVCLK_DIVIDE   (1),
        .CLKOUT0_DIVIDE_F(40.0)
    ) mmcm (
        .CLKIN1   (clk100),
        .CLKFBIN  (clkfb),
        .CLKFBOUT (clkfb),
        .CLKOUT0  (clk25_unbuf),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (),
        .CLKOUT3  (), .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (),
        .CLKFBOUTB(),
        .LOCKED   (locked),
        .PWRDWN   (1'b0),
        .RST      (1'b0)
    );
    BUFG bufg_clk (.I(clk25_unbuf), .O(clk));
`endif

    // Hold reset for a few cycles after lock or while the reset button is held.
    reg [1:0] rst_sync = 2'b11;
    reg [3:0] rst_cnt  = 4'hF;
    always @(posedge clk) begin
        rst_sync <= {rst_sync[0], ~(rst_n_in & locked)};
        if (rst_sync[1])             rst_cnt <= 4'hF;
        else if (rst_cnt != 0)       rst_cnt <= rst_cnt - 1'b1;
        rst <= (rst_cnt != 0);
    end
    initial rst = 1'b1;
endmodule
