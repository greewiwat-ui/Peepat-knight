// vga_sync: 640x480 @ 60 Hz timing, one pixel per clock (25 MHz).
//   Horizontal: 640 visible + 16 front porch + 96 sync + 48 back porch = 800
//   Vertical  : 480 visible + 10 front porch +  2 sync + 33 back porch = 525
// Sync pulses are active low.
module vga_sync (
    input  wire       clk,
    input  wire       rst,
    output reg  [9:0] x,          // current column 0..799
    output reg  [9:0] y,          // current line   0..524
    output wire       active,     // inside the 640x480 visible area
    output wire       hsync,
    output wire       vsync,
    output wire       frame_tick  // one-cycle pulse at the start of vertical blanking
);
    localparam H_VIS = 640, H_FP = 16, H_SYNC = 96, H_BP = 48, H_TOT = 800;
    localparam V_VIS = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33, V_TOT = 525;

    always @(posedge clk) begin
        if (rst) begin
            x <= 0;
            y <= 0;
        end else if (x == H_TOT - 1) begin
            x <= 0;
            y <= (y == V_TOT - 1) ? 10'd0 : y + 1'b1;
        end else begin
            x <= x + 1'b1;
        end
    end

    assign active     = (x < H_VIS) && (y < V_VIS);
    assign hsync      = ~((x >= H_VIS + H_FP) && (x < H_VIS + H_FP + H_SYNC));
    assign vsync      = ~((y >= V_VIS + V_FP) && (y < V_VIS + V_FP + V_SYNC));
    assign frame_tick = (x == 0) && (y == V_VIS);
endmodule
