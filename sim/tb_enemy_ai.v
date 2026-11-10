// tb_enemy_ai: checks that a slime trapped behind a crate wall finds its way
// around it (wall-following detour) instead of getting stuck forever.
//
// Scene: room template 4 (a big cross of crates). The slime starts in the
// pocket right of the vertical bar and above the horizontal bar; the player
// is on the far left, strafing up and down. The only way out is up and over
// the top of the bar.
//
// Run: iverilog -g2005 -o sim/tb_ai.vvp sim/tb_enemy_ai.v src/game_core.v src/room_map.v src/lfsr.v && vvp sim/tb_ai.vvp
`timescale 1ns/1ps
module tb_enemy_ai;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(6'd0), .p2_cmd(6'd0),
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
        force g.room_tpl = 3'd4;                           // cross room
        for (i = 1; i < 8; i = i + 1) g.ealive[i] = 0;
        g.ealive[0] = 1; g.etype[0] = 0; g.ex[0] = 338; g.ey[0] = 205; g.edet[0] = 0;
        g.px[0] = 40; g.py[0] = 175;

        for (f = 0; f < 400 && escaped_at < 0; f = f + 1) begin
            g.pinv[0] = 63;                                // keep the player alive
            // the player strafes up and down, so the slime keeps sliding along the
            // wall instead of standing still -- it must still find the way around
            g.py[0] = ((f % 80) < 40) ? 246 - 3 * (f % 40) : 126 + 3 * (f % 40);
            frame;
            if (g.ex[0] < 300) escaped_at = f;             // left of the vertical bar
        end
        if (escaped_at >= 0) $display("PASS  slime got around the crates after %0d frames", escaped_at);
        else                 $display("FAIL  slime is still stuck behind the crates");
        if (escaped_at >= 0) $display("ALL CHECKS PASSED");
        $finish;
    end
endmodule
