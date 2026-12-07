// tb_levels: checks the EXP / level system in game_core.
//
// Each player earns his own EXP for the kills his shots make (resistor/LED 1,
// op-amp 2, capacitor 3, Nexys A7 5, boss 15) and changes outfit on his own:
//   LV1 student uniform -> LV2 shop jacket at 25 EXP -> LV3 graduation gown at 100 EXP
// A level-up shows the LEVEL UP banner, flashes the screen, refills HP and
// energy and gives a short invincibility. LV2 adds damage; LV3 adds more,
// fires twice as fast and pays half energy.
//
// Enemies are put next to the hero with 1 HP and he shoots them for real.
// Run: iverilog -g2005 -o sim/tb_lv.vvp sim/tb_levels.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp sim/tb_lv.vvp
`timescale 1ns/1ps
module tb_levels;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    reg [6:0] p1 = 0, p2 = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(p1), .p2_cmd(p2),
                 .start_btn(start), .two_player_sw(1'b1), .auto_aim(1'b1), .pause(1'b0), .quit(1'b0), .rnd(rnd));

    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (6000) @(posedge clk); end endtask
    task frames(input integer n); integer q; begin for (q = 0; q < n; q = q + 1) frame; end endtask

    integer fails = 0;
    task check(input cond, input [8*56-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s (exp %0d/%0d, outfits %0d/%0d)", msg, g.exp_p0, g.exp_p1, g.pform[0], g.pform[1]); fails = fails + 1; end
        end
    endtask

    // put a 1-HP enemy of type t beside hero `who` and let him shoot until it is gone
    task kill_by(input who, input [2:0] t);
        integer n;
        begin
            @(negedge clk);
            g.ealive[0] = 1; g.espawn[0] = 0; g.etype[0] = t; g.ehp[0] = 1;
            g.ex[0] = g.px[who] + 10'd70; g.ey[0] = g.py[who];
            g.pen[who] = 8'd200;
            n = 0;
            if (who) p2 = 7'b0010000; else p1 = 7'b0010000;
            while (g.ealive[0] && n < 60) begin frame; n = n + 1; end
            p1 = 0; p2 = 0;
            frames(2);
        end
    endtask
    task kill(input [2:0] t); kill_by(1'b0, t); endtask

    integer cd, e1, e2, hp;
    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);
        @(negedge clk); for (cd = 0; cd < 8; cd = cd + 1) g.ealive[cd] = 0;   // a quiet room
        g.spawn_left = 0; g.waves_left = 0;
        frames(2);
        check(g.exp_p0 == 0 && g.exp_p1 == 0 && g.pform[0] == 0 && g.pform[1] == 0, "both start at LV1 in the student uniform");

        kill(3'd0);  check(g.exp_p0 == 1,  "resistor gives 1 EXP");
        kill(3'd1);  check(g.exp_p0 == 3,  "op-amp gives 2 EXP");
        kill(3'd2);  check(g.exp_p0 == 6,  "capacitor gives 3 EXP");
        kill(3'd4);  check(g.exp_p0 == 11, "Nexys A7 gives 5 EXP");
        check(g.pform[0] == 0,              "still LV1 at 11 EXP");
        check(g.exp_p1 == 0,                "P1's kills give P2 nothing");

        @(negedge clk); g.php[0] = 2; g.exp_p0 = 8'd24;
        kill(3'd3);                                             // LED: 25 EXP
        check(g.exp_p0 == 25,                                   "LED gives 1 EXP");
        check(g.pform[0] == 1,                                  "25 EXP: P1 reaches LV2 (shop jacket)");
        check(g.pform[1] == 0,                                  "P2 stays LV1 (levels are per player)");
        check(g.banner_kind == 8 && g.banner_arg == 1 && g.banner_t != 0,         "LEVEL UP banner: P1 LV2 SHOP SHIRT");
        check(g.php[0] == 6 && g.pen[0] == 200,                 "level-up refills HP and energy");
        check(g.flash_t != 0 || g.ptr[0] != 0,                  "screen flash + level-up time");
        check(!g.hurtable0,                                     "invincible while levelling up");
        frames(70);
        check(g.hurtable0,                                      "vulnerable again afterwards");

        // P2 earns his own EXP with his own shots
        kill_by(1'b1, 3'd2);
        check(g.exp_p1 == 3 && g.exp_p0 == 25,                  "P2's kill goes to P2 only");
        @(negedge clk); g.exp_p1 = 8'd24;
        kill_by(1'b1, 3'd0);
        check(g.pform[1] == 1 && g.pform[0] == 1,               "P2 reaches LV2 on his own");
        check(g.banner_kind == 8 && g.banner_arg == 5'b01001,   "LEVEL UP banner names P2");
        frames(70);

        @(negedge clk); g.exp_p0 = 8'd99;
        kill(3'd0);
        check(g.pform[0] == 2 && g.pform[1] == 1,               "100 EXP: P1 reaches LV3 (graduation gown), P2 still LV2");
        check(g.banner_arg == 2,                                "LEVEL UP banner: LV3 GRADUATE");
        frames(70);

        // LV3 bonuses with a shotgun (drop it on the hero like a chest does)
        @(negedge clk);
        g.ix[7] = g.px[0]; g.iy[7] = g.py[0]; g.itype[7] = 3'd4;
        g.idata[7] = {2'd0, 3'd1}; g.ilock[7] = 0; g.ialv[7] = 1;
        frames(3);
        p1 = 7'b0010000; frame; p1 = 0;
        cd = g.pfcd[0];
        check(cd <= 13 && cd >= 11,                             "LV3: shotgun cooldown halved (26 -> 13)");
        check(g.bdmg[0] == 4 && g.bdmg[1] == 4 && g.bdmg[2] == 4, "LV3: pellet damage 2 + 2");
        frames(30);
        @(negedge clk); g.pen[0] = 8'd100; e1 = 100;
        p1 = 7'b0010000; frame; p1 = 0;
        e2 = g.pen[0];
        // shotgun costs 2 at LV1-2, 1 at LV3 (energy may also tick up by 1 in that frame)
        check(g.pfcd[0] != 0 && e2 >= 99 && e2 <= 100,         "LV3: half energy per shot");

        // EXP never wraps past 255
        @(negedge clk); g.exp_p0 = 8'd252;
        kill(3'd4);
        check(g.exp_p0 == 255,                                 "EXP stops at 255");

        if (fails == 0) $display("ALL CHECKS PASSED");
        else            $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
