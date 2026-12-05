// tb_prof: checks Prof. Gravity (floor 2 boss) in game_core.
//
//   attack 0  void orbs      : 3 big dark orbs (k_pz 4) that bounce off the arena walls
//   attack 1  gravity well   : a black hole near the knight pulls him in; its core hurts
//   attack 2  gravity crush  : a mark under the knight slams 0.8 s later for 2 damage,
//                              unless he has walked out of it
//
// The professor is put straight into the boss arena with P1.
// Run: iverilog -g2005 -o /tmp/tb_p.vvp sim/tb_prof.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp /tmp/tb_p.vvp
`timescale 1ns/1ps
module tb_prof;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    reg [6:0] p1 = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(p1), .p2_cmd(7'd0),
                 .start_btn(start), .two_player_sw(1'b0), .auto_aim(1'b1), .pause(1'b0), .rnd(rnd));

    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (6000) @(posedge clk); end endtask
    task frames(input integer n); integer q; begin for (q = 0; q < n; q = q + 1) frame; end endtask

    integer fails = 0;
    task check(input cond, input [8*64-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    integer k, n, c4, bounced, d0, x0, y0, hp0, dist0, dist1;
    task count; begin c4 = 0; for (k = 0; k < 32; k = k + 1) if (g.kalv[k] && g.kpz[k] == 4) c4 = c4 + 1; end endtask
    task safe; begin @(negedge clk); g.php[0] = 6; g.psh[0] = 0; g.pinv[0] = 6'd30; end endtask
    task boss_at(input [1:0] pat);
        begin
            @(negedge clk);
            g.balive = 1; g.boss_k = 2; g.bx_b = 288; g.by_b = 120; g.bhp = 200; g.bmax = 200;
            g.bintro = 0; g.bpat = pat; g.btim = 0; g.bcnt = 0;
            g.gw_t = 0; for (k = 0; k < 4; k = k + 1) g.gc_t[k] = 0;
            for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        end
    endtask

    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);
        @(negedge clk);
        for (k = 0; k < 8; k = k + 1) g.ealive[k] = 0;
        g.spawn_left = 0; g.waves_left = 0;
        g.room_pic_r = 3'd5;                                    // the boss arena
        g.px[0] = 300; g.py[0] = 380;
        boss_at(2'd0);
        #1 check(g.boss_kind == 2'd2, "boss_kind output says Prof. Gravity");

        // ---- void orbs
        safe; frame; count;
        check(c4 == 3, "void orbs: 3 big orbs");
        @(negedge clk); g.px[0] = 40; g.py[0] = 120;            // out of the way, so they reach a wall
        bounced = 0;
        for (n = 0; n < 200 && !bounced; n = n + 1) begin
            safe; frame;
            for (k = 0; k < 32; k = k + 1) if (g.kalv[k] && g.kpz[k] == 4 && g.kt[k] < 3) bounced = 1;
        end
        check(bounced, "a void orb bounces off a wall and keeps going");

        // ---- gravity well
        @(negedge clk); g.px[0] = 300; g.py[0] = 380;
        boss_at(2'd1);
        safe; frame;
        check(g.gw_on, "gravity well opens");
        check(g.gw_x >= 60 && g.gw_x <= 580 && g.gw_y >= 130 && g.gw_y <= 420, "... inside the arena");
        @(negedge clk); g.btim = 8'd200;                         // no new attack while we measure
        g.px[0] = g.gw_x - 16 + 90; g.py[0] = g.gw_y - 20;       // 90 px to the right of it
        dist0 = 90;
        for (n = 0; n < 30; n = n + 1) begin safe; frame; end
        dist1 = g.px[0] + 16 - g.gw_x;
        $display("   distance to the well: %0d -> %0d px in 30 frames (no keys pressed)", dist0, dist1);
        check(dist1 <= dist0 - 25, "the well pulls the knight in");
        @(negedge clk); g.pinv[0] = 0; g.psh[0] = 0; g.php[0] = 6; g.px[0] = g.gw_x - 16; g.py[0] = g.gw_y - 20;
        frame;
        check(g.php[0] < 6, "the core of the well hurts");
        n = 0;
        while (g.gw_on && n < 300) begin safe; frame; n = n + 1; end
        check(!g.gw_on && n > 100, "the well closes after a few seconds");

        // ---- gravity crush
        @(negedge clk); g.px[0] = 300; g.py[0] = 380;
        boss_at(2'd2);
        safe; frame;
        check(g.gc_on[0], "gravity crush: a mark appears");
        check(g.gc_x_flat[9:0] == 316 && g.gc_y_flat[9:0] == 402, "... under the knight");
        @(negedge clk); g.btim = 8'd200; g.pinv[0] = 0; g.psh[0] = 0; g.php[0] = 6; g.preg[0] = 8'd200;
        hp0 = 6;
        n = 0;
        while (g.gc_on[0] && n < 80) begin @(negedge clk); g.preg[0] = 8'd200; frame; n = n + 1; end
        check(g.php[0] == hp0 - 2, "standing still: the slam does 2 damage");
        // walk out of the next one in time
        boss_at(2'd2);
        @(negedge clk); g.px[0] = 300; g.py[0] = 380;
        safe; frame;
        @(negedge clk); g.btim = 8'd200; g.pinv[0] = 0; g.php[0] = 6; g.psh[0] = 0;
        p1 = 7'b0000100;                                        // walk left
        n = 0;
        while (g.gc_on[0] && n < 80) begin @(negedge clk); g.preg[0] = 8'd200; frame; n = n + 1; end
        p1 = 0;
        check(g.php[0] == 6, "walking out of the mark in time: no damage");

        if (fails == 0) $display("ALL CHECKS PASSED"); else $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
