// tb_enemy_ai: checks that a slime trapped behind a crate wall finds its way
// around it (wall-following detour) instead of getting stuck forever.
//
// Scene: room template 3 (four crate walls). The slime starts right behind the
// upper-left wall (tile column 11, rows 4-10); the knight is on the far left,
// strafing up and down. Going up is a dead end (the gap above the wall is too
// small), so the slime has to follow the wall down and around its lower end.
//
// Run: iverilog -g2005 -o sim/tb_ai.vvp sim/tb_enemy_ai.v src/game_core.v src/room_map.v src/lfsr.v && vvp sim/tb_ai.vvp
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
        force g.room_tpl = 3'd3;                           // crate walls
        force g.room_idx = 3'd2;                           // not room 1 (the picture room has its own layout)
        for (i = 1; i < 8; i = i + 1) g.ealive[i] = 0;
        for (i = 0; i < 8; i = i + 1) g.ialv[i] = 0;
        g.ealive[0] = 1; g.etype[0] = 0; g.ex[0] = 196; g.ey[0] = 100; g.edet[0] = 0;
        g.espawn[0] = 0; g.ehp[0] = 20;
        g.px[0] = 40; g.py[0] = 100;

        for (f = 0; f < 400 && escaped_at < 0; f = f + 1) begin
            g.pinv[0] = 63;                                // keep the player alive
            // the player strafes up and down, so the slime keeps sliding along the
            // wall instead of standing still -- it must still find the way around
            g.py[0] = ((f % 80) < 40) ? 160 - 2 * (f % 40) : 80 + 2 * (f % 40);
            frame;
            if (g.ex[0] < 150) escaped_at = f;             // got past the wall to the left
        end
        if (escaped_at >= 0) $display("PASS  slime got around the crates after %0d frames", escaped_at);
        else                 $display("FAIL  slime is still stuck behind the crates");
        if (escaped_at >= 0) $display("ALL CHECKS PASSED");
        $finish;
    end
endmodule
