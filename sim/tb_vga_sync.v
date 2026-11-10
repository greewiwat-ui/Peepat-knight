// tb_vga_sync: measures the timing produced by vga_sync over two frames and
// compares it with the 640x480 @ 60 Hz standard.
//
// Run: iverilog -g2005 -o sim/tb_vga.vvp sim/tb_vga_sync.v src/vga_sync.v && vvp sim/tb_vga.vvp
`timescale 1ns/1ps
module tb_vga_sync;
    reg clk = 0;
    always #20 clk = ~clk;
    reg rst = 1;

    wire [9:0] x, y;
    wire active, hs, vs, tick;
    vga_sync dut (.clk(clk), .rst(rst), .x(x), .y(y), .active(active),
                  .hsync(hs), .vsync(vs), .frame_tick(tick));

    integer clocks = 0, hs_low = 0, hs_period = 0, last_hs_fall = -1;
    integer vis_in_line = 0, max_vis = 0, ticks = 0, vs_low_lines = 0;
    integer frame_clocks = 0, last_tick = -1;
    reg hs_d = 1;

    always @(posedge clk) if (!rst) begin
        clocks = clocks + 1;
        hs_d <= hs;
        if (hs_d && !hs) begin
            if (last_hs_fall >= 0) hs_period = clocks - last_hs_fall;
            last_hs_fall = clocks;
            if (vis_in_line > max_vis) max_vis = vis_in_line;
            vis_in_line = 0;
            if (!vs) vs_low_lines = vs_low_lines + 1;
        end
        if (!hs) hs_low = hs_low + 1;
        if (active) vis_in_line = vis_in_line + 1;
        if (tick) begin
            ticks = ticks + 1;
            if (last_tick >= 0) frame_clocks = clocks - last_tick;
            last_tick = clocks;
        end
    end

    integer fails = 0;
    task check(input cond, input [8*48-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    initial begin
        repeat (3) @(posedge clk); rst = 0;
        repeat (2 * 800 * 525 + 10) @(posedge clk);
        $display("line = %0d clocks, frame = %0d clocks, visible pixels per line = %0d",
                 hs_period, frame_clocks, max_vis);
        check(hs_period == 800,               "800 clocks per line");
        check(frame_clocks == 800 * 525,      "525 lines per frame");
        check(max_vis == 640,                 "640 visible pixels per line");
        check(hs_low == 96 * 525 * 2,         "HSYNC pulse is 96 clocks");
        check(vs_low_lines == 2 * 2,          "VSYNC pulse is 2 lines");
        check(ticks == 2,                     "one frame_tick per frame");
        if (fails == 0) $display("ALL CHECKS PASSED");
        else            $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
