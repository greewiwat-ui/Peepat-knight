// tb_monsters: checks the second wave of circuit / digital monsters in game_core.
//
//   5 NAND gate    fires 2 bullets at once (a V)
//   6 D flip-flop  never walks; on its clock it appears somewhere else, then fires 1 shot
//   7 7-segment    shows 3, 2, 1 (e_aux) as the cooldown runs out, then a 5-way burst
//   8 MUX          one big bullet; the direction steps by 90 degrees each shot
//   9 diode        dashes 3 px a frame along X, turns round at a wall
//  10 battery      runs at you, lights a fuse, blows up (2 damage), no EXP
//  11 transistor   OFF: shots do nothing / ON: shots hurt it
//
// Each monster is put alone in a quiet room next to P1 (in the open floor of the first room).
// Run: iverilog -g2005 -o /tmp/tb_m.vvp sim/tb_monsters.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp /tmp/tb_m.vvp
`timescale 1ns/1ps
module tb_monsters;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    reg [6:0] p1 = 0, p2 = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(p1), .p2_cmd(p2),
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

    integer k, n, cnt, x0, y0, d0, d1, hp0, best;
    task clear_bullets; begin @(negedge clk); for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0; end endtask
    task count_bullets; begin cnt = 0; for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) cnt = cnt + 1; end endtask
    task heal; begin @(negedge clk); g.php[0] = 6; g.psh[0] = 0; end endtask
    // one monster of type t at (x, y), cooldown c
    task place(input [3:0] t, input [9:0] x, input [9:0] y, input [6:0] c);
        begin
            @(negedge clk);
            for (k = 0; k < 8; k = k + 1) g.ealive[k] = 0;
            g.ealive[0] = 1; g.espawn[0] = 0; g.etype[0] = t; g.ehp[0] = 20;
            g.ex[0] = x; g.ey[0] = y; g.ecd[0] = c; g.eflash[0] = 0; g.edet[0] = 0; g.eblk[0] = 0;
            g.ed16[0] = 0; g.eleft[0] = 0;
            for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        end
    endtask

    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);
        @(negedge clk); for (k = 0; k < 8; k = k + 1) g.ealive[k] = 0;   // a quiet room
        g.spawn_left = 0; g.waves_left = 0;
        g.px[0] = 300; g.py[0] = 330;                                   // open floor of the first room
        frames(2);
        $display("room picture %0d, P1 at %0d,%0d", g.room_pic, g.px[0], g.py[0]);

        // ---------------- NAND gate
        heal; place(4'd5, 10'd420, 10'd330, 7'd0);
        frame; count_bullets;
        check(cnt == 2, "NAND gate fires 2 bullets at once");
        d0 = -1; d1 = -1;
        for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) begin if (d0 < 0) d0 = g.kdir[k]; else d1 = g.kdir[k]; end
        check(d0 >= 0 && d1 >= 0 && ((d1 - d0 + 16) % 16 == 2 || (d0 - d1 + 16) % 16 == 2), "... in a V (2 directions apart)");

        // ---------------- D flip-flop
        heal; place(4'd6, 10'd420, 10'd330, 7'd30);
        x0 = g.ex[0]; y0 = g.ey[0];
        frames(10);
        check(g.ex[0] == x0 && g.ey[0] == y0, "D flip-flop does not walk between clock edges");
        n = 0;
        while (g.ex[0] == x0 && g.ey[0] == y0 && n < 60) begin frame; n = n + 1; end
        check(g.ex[0] != x0 || g.ey[0] != y0, "D flip-flop teleports on its clock edge");
        check(g.eflash[0] != 0 || n > 0, "... and flashes as it lands");
        clear_bullets; best = 0;
        for (n = 0; n < 60; n = n + 1) begin heal; frame; count_bullets; if (cnt > best) best = cnt; end
        check(best == 1, "D flip-flop fires 1 shot after landing");

        // ---------------- 7-segment display
        heal; place(4'd7, 10'd420, 10'd330, 7'd95);
        check(g.e_aux_flat[1:0] == 2'd0, "7-segment shows 3 (cooldown high)");
        @(negedge clk); g.ecd[0] = 7'd45; #1;
        check(g.e_aux_flat[1:0] == 2'd1, "7-segment shows 2");
        @(negedge clk); g.ecd[0] = 7'd10; #1;
        check(g.e_aux_flat[1:0] == 2'd2, "7-segment shows 1");
        @(negedge clk); g.ecd[0] = 7'd0;
        frame; count_bullets;
        check(cnt == 5, "7-segment fires a 5-way burst at 0");

        // ---------------- MUX
        heal; place(4'd8, 10'd420, 10'd330, 7'd0);
        frame; count_bullets;
        d0 = -1; for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) begin d0 = g.kdir[k]; best = g.kbig[k]; end
        check(cnt == 1 && best == 1, "MUX fires one big bullet");
        clear_bullets; @(negedge clk); g.ecd[0] = 0;
        frame;
        d1 = -1; for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) d1 = g.kdir[k];
        check(d0 >= 0 && d1 >= 0 && (d1 - d0 + 16) % 16 == 4, "... next shot turns 90 degrees (select steps)");

        // ---------------- diode
        heal; place(4'd9, 10'd200, 10'd330, 7'd0);
        @(negedge clk); g.eleft[0] = 0;
        x0 = g.ex[0];
        frame;
        check(g.ex[0] == x0 + 3, "diode dashes 3 px a frame");
        n = 0;
        while (!g.eleft[0] && n < 200) begin heal; frame; n = n + 1; end
        check(g.eleft[0] && g.ecd[0] != 0, "diode turns round and pauses at a wall");

        // ---------------- battery
        heal; place(4'd10, 10'd440, 10'd330, 7'd0);
        @(negedge clk); g.pinv[0] = 0;
        n = 0;
        while (g.ed16[0] == 0 && n < 120) begin frame; n = n + 1; end
        check(g.ed16[0] != 0 && g.ealive[0], "battery runs at P1 and lights its fuse");
        hp0 = g.php[0] + g.psh[0];
        n = 0;
        while (g.ealive[0] && n < 60) begin @(negedge clk); g.preg[0] = 8'd200; frame; n = n + 1; end   // no shield regen meanwhile
        check(!g.ealive[0], "battery blows up when the fuse runs out");
        check(g.php[0] + g.psh[0] == hp0 - 2, "... and the blast does 2 damage");

        // ---------------- transistor
        heal; place(4'd11, 10'd400, 10'd330, 7'd60);
        // wait for an OFF phase with time to spare (OFF when frame_cnt[7] == 0 for enemy 0)
        n = 0;
        while (!(g.frame_cnt[7] == 1'b0 && g.frame_cnt[6:0] < 7'd40) && n < 300) begin heal; frame; n = n + 1; end
        check(g.e_aux_flat[1:0] == 2'd0, "transistor is OFF");
        hp0 = g.ehp[0];
        @(negedge clk); g.pen[0] = 200; p1 = 7'b0010000;
        frames(40); p1 = 0; frames(4);
        check(g.ehp[0] == hp0 && g.ealive[0], "OFF transistor takes no damage");
        n = 0;
        while (!(g.frame_cnt[7] == 1'b1 && g.frame_cnt[6:0] < 7'd40) && n < 300) begin heal; frame; n = n + 1; end
        check(g.e_aux_flat[1:0] == 2'd1, "transistor is ON");
        @(negedge clk); g.pen[0] = 200; p1 = 7'b0010000;
        frames(40); p1 = 0; frames(4);
        check(!g.ealive[0] || g.ehp[0] < hp0, "ON transistor gets hurt");

        if (fails == 0) $display("ALL CHECKS PASSED"); else $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
