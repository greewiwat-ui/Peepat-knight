// tb_picture_rooms: in the lecture hall a knight can walk along each gap
// between the rows of benches, and in the meeting room along each gap between
// the rows of chairs of both table groups; the tables still block him. In the
// club room the floor round the big table (over the chairs) is free and the
// table blocks.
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
    integer f, i, gy, fails = 0, x0, x1;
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

        // ---- club room ----
        @(negedge clk); g.room_pic_r = 3'd4;
        frame;
        @(negedge clk); g.px[0] = 180; g.py[0] = 396; cmd = 7'b0000001;     // up the aisle left of the table
        for (f = 0; f < 140; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 0;
        if (g.py[0] < 210) $display("PASS  club room: walked up the left aisle to y=%0d", g.py[0]);
        else begin $display("FAIL  club room: stuck in the left aisle at y=%0d", g.py[0]); fails = fails + 1; end
        @(negedge clk); g.px[0] = 300; g.py[0] = 400; cmd = 7'b0000001;     // straight at the table
        for (f = 0; f < 40; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 0;
        if (g.py[0] + 4 >= 376) $display("PASS  club room: the table blocks (stopped at y=%0d)", g.py[0]);
        else begin $display("FAIL  club room: walked into the table: y=%0d", g.py[0]); fails = fails + 1; end
        @(negedge clk); g.px[0] = 330; g.py[0] = 400; cmd = 7'b0001000;     // right, round to the corner
        for (f = 0; f < 40; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 7'b0000001;
        for (f = 0; f < 80; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 0;
        if (g.py[0] < 330) $display("PASS  club room: reached the right corner (%0d,%0d)", g.px[0], g.py[0]);
        else begin $display("FAIL  club room: could not reach the right corner (%0d,%0d)", g.px[0], g.py[0]); fails = fails + 1; end

        @(negedge clk); g.px[0] = 214; g.py[0] = 396; cmd = 7'b0000001;     // up over the left chairs
        for (f = 0; f < 140; f = f + 1) begin g.pinv[0] = 63; frame; end
        cmd = 0;
        if (g.py[0] < 200) $display("PASS  club room: walked up past the chairs to y=%0d", g.py[0]);
        else begin $display("FAIL  club room: stuck by the chairs at y=%0d", g.py[0]); fails = fails + 1; end

        // all the way round the big table: left, up, right along the back, down
        @(negedge clk); g.px[0] = 300; g.py[0] = 396;
        cmd = 7'b0000100; for (f = 0; f < 60; f = f + 1) begin g.pinv[0] = 63; frame; end   // to x ~200
        @(negedge clk); g.px[0] = 196;
        cmd = 7'b0000001; for (f = 0; f < 90; f = f + 1) begin g.pinv[0] = 63; frame; end   // up the left side
        x0 = g.py[0];
        cmd = 7'b0001000; for (f = 0; f < 90; f = f + 1) begin g.pinv[0] = 63; frame; end   // along the back
        x1 = g.px[0];
        @(negedge clk); g.px[0] = 428;
        cmd = 7'b0000010; for (f = 0; f < 90; f = f + 1) begin g.pinv[0] = 63; frame; end   // down the right side
        cmd = 0;
        if (x0 < 190 && x1 > 420 && g.py[0] > 376)
            $display("PASS  club room: walked round the table (back lane y=%0d, reached x=%0d, back to y=%0d)", x0, x1, g.py[0]);
        else begin
            $display("FAIL  club room: could not walk round the table (back lane y=%0d, x=%0d, end y=%0d)", x0, x1, g.py[0]);
            fails = fails + 1;
        end

        if (fails == 0) $display("ALL CHECKS PASSED");
        $finish;
    end
endmodule
