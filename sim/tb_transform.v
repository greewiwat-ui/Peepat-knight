// tb_transform: checks the three-form transformation system in game_core.
//
// Weapons are dropped as items right on the knight (exactly like a chest drop),
// so the real pick-up code runs:
//   pistol                 -> Knight
//   shotgun                -> Armored Trooper   (gun path, form 2)
//   shotgun x2 more (LV3)  -> Shadow Gunslinger (gun path, form 3), fires twice as fast
//   nova staff (swap)      -> Apprentice Mage   (staff path, form 2)
//   nova staff x2 (LV3)    -> Archmage          (staff path, form 3), half energy cost
//   swap back to pistol    -> Knight again
// Each transformation must show the TRANSFORM banner, flash the screen and give
// a short invincibility.
//
// Run: iverilog -g2005 -o sim/tb_tf.vvp sim/tb_transform.v src/game_core.v src/room_map.v src/lfsr.v && vvp sim/tb_tf.vvp
`timescale 1ns/1ps
module tb_transform;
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
    task check(input cond, input [8*56-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    // drop a weapon item on the knight (like a chest does)
    task drop(input [2:0] w, input [1:0] lv);
        begin
            @(negedge clk);
            g.ix[7] = g.px[0]; g.iy[7] = g.py[0]; g.itype[7] = 3'd4;
            g.idata[7] = {lv, w}; g.ilock[7] = 0; g.ialv[7] = 1;
            frames(2);
        end
    endtask

    integer cd1, cd2, e1, e2;
    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);
        @(negedge clk); for (cd1 = 0; cd1 < 8; cd1 = cd1 + 1) g.ealive[cd1] = 0;   // a quiet room
        g.spawn_left = 0; g.waves_left = 0;
        frames(2);
        check(g.pform[0] == 0, "starts as the Knight (pistol)");

        drop(3'd1, 2'd0);                                       // shotgun
        check(g.pform[0] == 1,                    "shotgun -> Armored Trooper");
        check(g.banner_kind == 8 && g.banner_arg == 1, "TRANSFORM banner: ARMORED TROOPER");
        check(g.flash_t != 0 && g.ptr[0] != 0,    "screen flash + transformation time");
        check(!g.hurtable0,                       "invincible while transforming");
        frames(70);
        check(g.hurtable0,                        "vulnerable again afterwards");

        drop(3'd1, 2'd0);                                       // same weapon: LV2
        check(g.pl1[0] == 1 && g.pform[0] == 1,   "shotgun LV2 keeps the Trooper form");
        drop(3'd1, 2'd0);                                       // LV3
        check(g.pl1[0] == 2 && g.pform[0] == 2,   "shotgun LV3 -> Shadow Gunslinger");
        check(g.banner_arg == 2,                  "TRANSFORM banner: SHADOW GUNSLINGER");
        frames(70);
        // the Gunslinger fires twice as fast
        p1 = 7'b0010000; frame; p1 = 0;
        cd2 = g.pfcd[0];
        check(cd2 <= 11 && cd2 >= 9,              "Gunslinger: shotgun cooldown halved (22 -> 11)");
        check(g.bdmg[0] == 5 || g.bdmg[1] == 5 || g.bdmg[2] == 5, "Gunslinger: pellet damage 3 + 2");
        frames(20);

        drop(3'd5, 2'd0);                                       // nova staff: hands full -> swap
        check(g.pform[0] == 3,                    "nova staff -> Apprentice Mage");
        check(g.pw1[0] == 5 && g.idata[7][2:0] == 1, "old shotgun left on the floor");
        @(negedge clk); g.ialv[7] = 0;                          // tidy up
        frames(70);
        drop(3'd5, 2'd0); drop(3'd5, 2'd0);
        check(g.pform[0] == 4,                    "nova staff LV3 -> Archmage");
        frames(70);
        @(negedge clk); g.pen[0] = 8'd100;
        e1 = 100;
        p1 = 7'b0010000; frame; p1 = 0; frames(2);
        e2 = g.pen[0];
        check(e1 - e2 <= 5,                       "Archmage: nova costs half energy (10 -> 5)");

        // swap back to the pistol -> Knight, no fanfare
        p1 = 7'b1000000; frame; p1 = 0; frames(2);
        check(g.pslot[0] == 0 && g.pform[0] == 0, "swap to pistol -> Knight again");

        if (fails == 0) $display("ALL CHECKS PASSED");
        else            $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
