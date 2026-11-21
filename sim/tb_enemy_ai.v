// tb_enemy_ai: checks that an enemy blocked by furniture finds its way around
// it (wall-following detour) instead of getting stuck forever.
//
// Scene: the meeting room. A resistor starts in the open strip above the
// left group of tables; the hero is in the strip below it, strafing left and
// right. Walking straight down runs into a table top, so the resistor has to
// slide along the tables and find a way down, through the chair rows or round
// the end of the group. (It weaves for a while; at 1 px per frame on floor 1
// that takes about 10 s.)
//
// Run: iverilog -g2005 -o sim/tb_ai.vvp sim/tb_enemy_ai.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp sim/tb_ai.vvp
`timescale 1ns/1ps
module tb_enemy_ai;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(7'd0), .p2_cmd(7'd0),
                 .start_btn(start), .two_player_sw(1'b0), .auto_aim(1'b0), .pause(1'b0),
                 .rnd(rnd));

    // a short "frame": one frame_tick, then enough clocks for the update sequencer
    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (3000) @(posedge clk); end endtask

    integer f, escaped_at = -1, i;
    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0;
        repeat (6) frame;                                  // let the first wave spawn

        @(negedge clk);
        g.room_pic_r = 2'd3;                               // the meeting room
        for (i = 1; i < 8; i = i + 1) g.ealive[i] = 0;
        for (i = 0; i < 8; i = i + 1) g.ialv[i] = 0;
        g.ealive[0] = 1; g.etype[0] = 0; g.ex[0] = 200; g.ey[0] = 120; g.edet[0] = 0;
        g.espawn[0] = 0; g.ehp[0] = 20;
        g.px[0] = 200; g.py[0] = 384;

        for (f = 0; f < 1500 && escaped_at < 0; f = f + 1) begin
            g.pinv[0] = 63;                                // keep the player alive
            // the player strafes left and right below the island, so the enemy
            // keeps sliding along the tables -- it must still find the way round
            g.px[0] = ((f % 120) < 60) ? 160 + 2 * (f % 60) : 280 - 2 * (f % 60);
            frame;
            if (g.ey[0] > 352) escaped_at = f;             // got round the island
        end
        if (escaped_at >= 0) $display("PASS  resistor got past the tables after %0d frames", escaped_at);
        else                 $display("FAIL  resistor is still stuck behind the tables (at %0d,%0d)", g.ex[0], g.ey[0]);
        if (escaped_at >= 0) $display("ALL CHECKS PASSED");
        $finish;
    end
endmodule
