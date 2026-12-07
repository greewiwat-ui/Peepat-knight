// tb_revive: checks the co-op revive in game_core (2 players).
//
//   - a player at 0 HP falls and stays in the room instead of leaving the game
//   - he gets up only while his partner stands next to him, after 2 s (120 frames),
//     with half his HP; stepping away resets the progress
//   - the game is over only when both players are down
//
// Run: iverilog -g2005 -o /tmp/tb_r.vvp sim/tb_revive.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp /tmp/tb_r.vvp
`timescale 1ns/1ps
module tb_revive;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(7'd0), .p2_cmd(7'd0),
                 .start_btn(start), .two_player_sw(1'b1), .auto_aim(1'b1), .pause(1'b0), .quit(1'b0), .rnd(rnd));

    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (6000) @(posedge clk); end endtask
    task frames(input integer n); integer q; begin for (q = 0; q < n; q = q + 1) frame; end endtask

    integer fails = 0;
    task check(input cond, input [8*64-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    integer k, n, got_up;
    // keep the room quiet: no monsters, nobody gets hurt by anything but us
    task quiet; begin @(negedge clk); for (k = 0; k < 8; k = k + 1) g.ealive[k] = 0;
                      for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
                      g.spawn_left = 0; g.waves_left = 0; end endtask

    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);
        quiet;
        g.room_pic_r = 4'd5;                                       // open arena, nothing in the way
        g.px[0] = 100; g.py[0] = 300; g.px[1] = 400; g.py[1] = 300;
        #1 check(g.two_p && g.palive[0] && g.palive[1], "two players in the game");

        // ---- P2 falls
        @(negedge clk); g.php[1] = 0; g.palive[1] = 0;
        quiet; frames(30);
        #1 check(g.state == 2'd1,                 "one player down: the game goes on");
        check(g.p_down_flat == 2'b10,             "P2 is shown as fallen");
        check(g.px[1] == 400 && g.py[1] == 300,   "the fallen player stays where he fell");

        // ---- partner far away: nothing happens
        frames(150);
        #1 check(!g.palive[1] && g.prev[1] == 0,  "no revive while the partner is far away");

        // ---- partner comes next to him, then walks off after 1 s: progress resets
        @(negedge clk); g.px[0] = 380; g.py[0] = 310;
        quiet; frames(60);
        #1 check(g.prev[1] >= 55 && !g.palive[1], "standing next to him fills the revive bar");
        @(negedge clk); g.px[0] = 200;
        frames(2);
        #1 check(g.prev[1] == 0,                  "walking away resets it");

        // ---- stand next to him for 2 s
        @(negedge clk); g.px[0] = 380;
        got_up = -1;
        for (n = 0; n < 140 && got_up < 0; n = n + 1) begin
            quiet; frame;
            if (g.palive[1]) got_up = n + 1;
        end
        $display("      P2 got up after %0d frames", got_up);
        check(got_up >= 118 && got_up <= 124,     "... revived after about 2 seconds");
        check(g.php[1] == 3,                      "... with half of his 6 HP");
        check(g.p_down_flat == 2'b00,             "nobody shown as fallen any more");

        // ---- both down: game over
        @(negedge clk); g.php[0] = 0; g.palive[0] = 0;
        frames(3);
        #1 check(g.state == 2'd1,                 "P1 down, P2 up: still playing");
        @(negedge clk); g.php[1] = 0; g.palive[1] = 0;
        frames(3);
        #1 check(g.state == 2'd2,                 "both down: game over");

        if (fails == 0) $display("ALL CHECKS PASSED"); else $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
