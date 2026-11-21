// tb_picture_rooms: in the lecture hall a knight can walk along each gap
// between the rows of benches, and in the meeting room along each gap between
// the rows of chairs of both table groups; the tables still block him.
`timescale 1ns/1ps
module tb_picture_rooms;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    reg [6:0] cmd = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(cmd), .p2_cmd(7'd0),
                 .start_btn(start), .two_player_sw(1'b0), .auto_aim(1'b0), .pause(1'b0), .rnd(rnd));
    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (3000) @(posedge clk); end endtask
    integer f, i, gy, fails = 0, x0;
    integer gaps [0:2];
    initial begin
        gaps[0] = 176; gaps[1] = 228; gaps[2] = 280;
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; repeat (6) frame;
        @(negedge clk);
        g.room_pic_r = 2'd2;
        for (i = 0; i < 8; i = i + 1) begin g.ealive[i] = 0; g.ialv[i] = 0; end
        frame;
        if (g.room_pic != 2) begin $display("FAIL room_pic=%0d", g.room_pic); fails = fails + 1; end
        for (gy = 0; gy < 3; gy = gy + 1) begin
            @(negedge clk); g.px[0] = 304; g.py[0] = gaps[gy];
            cmd = 7'b0000100;                           // walk left through the gap
            for (f = 0; f < 160; f = f + 1) begin g.pinv[0] = 63; frame; end
            cmd = 0;
            if (g.px[0] < 80) $display("PASS  gap %0d: walked from the aisle to x=%0d", gy, g.px[0]);
            else begin $display("FAIL  gap %0d: stopped at x=%0d", gy, g.px[0]); fails = fails + 1; end
        end
        // walking down from a gap must stop at the next bench edge
        @(negedge clk); g.px[0] = 150; g.py[0] = 176; cmd = 7'b0000010;
        for (f = 0; f < 60; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 0;
        if (g.py[0] + 27 < 216) $display("PASS  bench edge blocks: stopped at y=%0d", g.py[0]);
        else begin $display("FAIL  walked into the bench: y=%0d", g.py[0]); fails = fails + 1; end
        // ---- meeting room: the chair rows between the tables ----
        @(negedge clk); g.room_pic_r = 2'd3;
        frame;
        for (gy = 0; gy < 2; gy = gy + 1) begin
            // left group: from the middle aisle to the left
            @(negedge clk); g.px[0] = 330; g.py[0] = (gy == 0) ? 212 : 284;
            cmd = 7'b0000100;
            for (f = 0; f < 160; f = f + 1) begin g.pinv[0] = 63; frame; end
            cmd = 0;
            if (g.px[0] < 110) $display("PASS  meeting room, left tables, gap %0d: walked to x=%0d", gy, g.px[0]);
            else begin $display("FAIL  meeting room, left tables, gap %0d: stopped at x=%0d", gy, g.px[0]); fails = fails + 1; end
            // right group: from the middle aisle to the right
            @(negedge clk); g.px[0] = 330; g.py[0] = (gy == 0) ? 212 : 284;
            cmd = 7'b0001000;
            for (f = 0; f < 160; f = f + 1) begin g.pinv[0] = 63; frame; end
            cmd = 0;
            if (g.px[0] > 540) $display("PASS  meeting room, right tables, gap %0d: walked to x=%0d", gy, g.px[0]);
            else begin $display("FAIL  meeting room, right tables, gap %0d: stopped at x=%0d", gy, g.px[0]); fails = fails + 1; end
        end
        // walking down out of a gap stops at the next table top
        @(negedge clk); g.px[0] = 200; g.py[0] = 212; cmd = 7'b0000010;
        for (f = 0; f < 60; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 0;
        if (g.py[0] + 27 < 248) $display("PASS  meeting room table blocks: stopped at y=%0d", g.py[0]);
        else begin $display("FAIL  walked into the table: y=%0d", g.py[0]); fails = fails + 1; end

        if (fails == 0) $display("ALL CHECKS PASSED");
        $finish;
    end
endmodule
