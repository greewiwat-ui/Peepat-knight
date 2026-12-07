// tb_golem: checks The Ping boss (floor 1) in game_core.
//
//   attack 0  pizza toss   : a fan of 3 pizza slices (k_pz 1), 4 throws
//   attack 1  whole pizza  : one big pizza (k_pz 2) that splits into 8 slices in flight
//   attack 2  ground slam  : a ring of 16 rocks (k_pz 3) and a screen shake
//
// The golem is put straight into a quiet room with P1 (who is kept alive).
// Run: iverilog -g2005 -o /tmp/tb_g.vvp sim/tb_golem.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp /tmp/tb_g.vvp
`timescale 1ns/1ps
module tb_golem;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(7'd0), .p2_cmd(7'd0),
                 .start_btn(start), .two_player_sw(1'b0), .auto_aim(1'b1), .pause(1'b0), .quit(1'b0), .rnd(rnd));

    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (6000) @(posedge clk); end endtask
    task frames(input integer n); integer q; begin for (q = 0; q < n; q = q + 1) frame; end endtask

    integer fails = 0;
    task check(input cond, input [8*60-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    integer k, n, c1, c2, c3, p1, p2, best3, split, shook;
    task count; begin
        c1 = 0; c2 = 0; c3 = 0;
        for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) begin
            if (g.kpz[k] == 1) c1 = c1 + 1; else if (g.kpz[k] == 2) c2 = c2 + 1; else if (g.kpz[k] == 3) c3 = c3 + 1;
        end
    end endtask
    task heal; begin @(negedge clk); g.php[0] = 6; g.pinv[0] = 6'd30; end endtask

    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);
        @(negedge clk);
        for (k = 0; k < 8; k = k + 1) g.ealive[k] = 0;
        g.spawn_left = 0; g.waves_left = 0;
        g.px[0] = 300; g.py[0] = 420;
        // the golem, ready to attack
        g.balive = 1; g.boss_k = 1; g.bx_b = 288; g.by_b = 120; g.bhp = 150; g.bmax = 150;
        g.bintro = 0; g.bpat = 0; g.btim = 0; g.bcnt = 0; g.bang = 0;
        for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        #1 check(g.boss_kind == 2'd1, "boss_kind output says The Ping");

        // ---- pizza toss
        heal; frame; count;
        check(c1 == 3 && c2 == 0 && c3 == 0, "pizza toss: a fan of 3 pizza slices");

        // ---- whole pizza, then its split
        n = 0;
        while (c2 == 0 && n < 200) begin heal; frame; count; n = n + 1; end
        check(c2 == 1, "whole pizza thrown");
        split = 0;
        for (n = 0; n < 80 && !split; n = n + 1) begin
            p1 = c1; p2 = c2;
            heal; frame; count;
            if (c2 < p2 && c1 >= p1 + 7) split = 1;
        end
        check(split, "the whole pizza splits into 8 slices");

        // ---- ground slam
        best3 = 0; shook = 0;
        for (n = 0; n < 400 && best3 < 16; n = n + 1) begin
            heal; frame; count;
            if (c3 > best3) best3 = c3;
            if (c3 != 0 && g.shake_t != 0) shook = 1;
        end
        check(best3 == 16, "ground slam: a ring of 16 rocks");
        check(shook, "... and the screen shakes");

        // ---- thrown pizza flies over the tables; a plain orb does not
        @(negedge clk); g.balive = 0;
        for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        // find the "straight down" direction
        for (n = 0; n < 16 && p2 >= 0; n = n + 1) begin
            @(negedge clk); g.kalv[0] = 1; g.kpz[0] = 1; g.kbig[0] = 0; g.kspd[0] = 1; g.kdir[0] = n;
            g.kxq[0] = 300 << 2; g.kyq[0] = 380 << 2;
            heal; frame;
            if (g.kalv[0] && (g.kxq[0] >> 2) == 300 && (g.kyq[0] >> 2) > 380) begin p1 = n; p2 = -1; end
        end
        // down the left bench rows of the lecture hall: x 150 crosses the benches
        @(negedge clk); for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        g.kalv[0] = 1; g.kpz[0] = 1; g.kbig[0] = 0; g.kspd[0] = 1; g.kdir[0] = p1; g.kxq[0] = 150 << 2; g.kyq[0] = 120 << 2;
        g.kalv[1] = 1; g.kpz[1] = 0; g.kbig[1] = 0; g.kspd[1] = 1; g.kdir[1] = p1; g.kxq[1] = 170 << 2; g.kyq[1] = 120 << 2;
        for (n = 0; n < 50; n = n + 1) begin heal; frame; end
        $display("   room %0d: slice at y %0d (alive %0d), orb alive %0d", g.room_pic, g.kyq[0] >> 2, g.kalv[0], g.kalv[1]);
        check(g.kalv[0] || (g.kyq[0] >> 2) > 300, "a thrown pizza slice flies over the benches");
        check(!g.kalv[1], "a plain orb fired the same way stops at a bench");
        @(negedge clk); g.balive = 1; g.bpat = 0; g.btim = 0; g.bcnt = 0;

        // ---- back to the pizza toss, and the golem can be beaten
        n = 0;
        while (g.bpat != 0 && n < 200) begin heal; frame; n = n + 1; end
        check(g.bpat == 0, "attacks loop back to the pizza toss");
        @(negedge clk); g.bhp = 1;
        @(negedge clk); g.pen[0] = 200;
        force g.p1_cmd = 7'b0010000;
        n = 0;
        while (g.balive && n < 200) begin heal; frame; n = n + 1; end
        release g.p1_cmd;
        check(!g.balive, "the golem can be beaten");

        if (fails == 0) $display("ALL CHECKS PASSED"); else $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
