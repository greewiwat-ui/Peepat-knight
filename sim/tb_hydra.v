// tb_hydra: checks The CPE Hydra (floor 3 and up) in game_core.
//
//   - it takes two thirds of the damage (like having 1.5x the HP of the other bosses)
//   - its volleys come out of its three heads in turn, not out of its body
//   - walking into one of its heads hurts, not only its body
//   - it moves at half the speed of the other bosses
//
// The boss is put straight into the empty boss arena with P1.
// Run: iverilog -g2005 -o /tmp/tb_h.vvp sim/tb_hydra.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp /tmp/tb_h.vvp
`timescale 1ns/1ps
module tb_hydra;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, tick = 0, start = 0;
    wire [15:0] rnd;
    lfsr l (.clk(clk), .rst(rst), .q(rnd));
    game_core g (.clk(clk), .rst(rst), .frame_tick(tick), .p1_cmd(7'd0), .p2_cmd(7'd0),
                 .start_btn(start), .two_player_sw(1'b0), .auto_aim(1'b1), .pause(1'b0), .quit(1'b0), .rnd(rnd));

    task frame; begin @(negedge clk) tick = 1; @(negedge clk) tick = 0; repeat (6000) @(posedge clk); end endtask
    task frames(input integer n); integer q; begin for (q = 0; q < n; q = q + 1) frame; end endtask

    integer fails = 0;
    task check(input cond, input [8*64-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    integer k, n, v, nb, bx, by, dx, dy, near_head, near_body, heads_used, moved_h, moved_g;
    integer hcx [0:2]; integer hcy [0:2];
    reg [2:0] used;
    task heal; begin @(negedge clk); g.php[0] = 6; g.pinv[0] = 6'd30; end endtask
    task setup(input [1:0] kind); begin
        @(negedge clk);
        for (k = 0; k < 8; k = k + 1) g.ealive[k] = 0;
        for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        g.spawn_left = 0; g.waves_left = 0; g.room_pic_r = 4'd5;
        g.balive = 1; g.boss_k = kind; g.bx_b = 260; g.by_b = 200; g.bhp = 230; g.bmax = 230;
        g.bintro = 0; g.bpat = 0; g.btim = 0; g.bcnt = 0; g.bang = 0; g.hhead = 0;
    end endtask

    initial begin
        repeat (5) @(posedge clk); rst = 0;
        frame; start = 1; frame; start = 0; frames(2);

        // ---- damage: two thirds
        check(g.boss_dmg(5'd3, 1'b1) == 2 && g.boss_dmg(5'd6, 1'b1) == 4 && g.boss_dmg(5'd1, 1'b1) == 1,
              "Hydra takes 2/3 of the damage (3->2, 6->4, 1->1)");
        check(g.boss_dmg(5'd3, 1'b0) == 3 && g.boss_dmg(5'd6, 1'b0) == 6,
              "the other bosses take full damage");

        // ---- volleys come out of the heads, each head in turn
        setup(2'd0);
        g.px[0] = 290; g.py[0] = 420;
        near_head = 0; near_body = 0; used = 0;
        for (v = 0; v < 6; v = v + 1) begin
            nb = 0;
            for (n = 0; n < 200 && nb == 0; n = n + 1) begin
                heal; @(negedge clk); g.bx_b = 260; g.by_b = 200;      // hold it still
                frame;
                nb = 0; for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) nb = nb + 1;
            end
            // the head centres, and which one this volley is closest to
            hcx[0] = 260 - 20; hcy[0] = 200 - 31;
            hcx[1] = 260 + 33; hcy[1] = 200 - 58;
            hcx[2] = 260 + 86; hcy[2] = 200 - 31;
            for (k = 0; k < 32; k = k + 1) if (g.kalv[k]) begin
                bx = g.kxq[k] >> 2; by = g.kyq[k] >> 2;
                for (n = 0; n < 3; n = n + 1) begin
                    dx = bx + 5 - hcx[n]; dy = by + 5 - hcy[n];
                    if (dx < 0) dx = -dx; if (dy < 0) dy = -dy;
                    if (dx < 24 && dy < 24) begin near_head = near_head + 1; used[n] = 1'b1; end
                end
                dx = bx + 5 - 292; dy = by + 5 - 232;
                if (dx < 0) dx = -dx; if (dy < 0) dy = -dy;
                if (dx < 16 && dy < 16) near_body = near_body + 1;
            end
            @(negedge clk); for (k = 0; k < 32; k = k + 1) g.kalv[k] = 0;
        end
        $display("      bullets next to a head: %0d, next to the body centre: %0d, heads used: %b",
                 near_head, near_body, used);
        check(near_head > 0 && near_body == 0, "the Hydra shoots from its heads, not its body");
        check(used == 3'b111,                  "... all three heads take turns");

        // ---- touching a head hurts
        setup(2'd0);
        @(negedge clk);
        g.px[0] = 260 + 33 - 16; g.py[0] = 200 - 58 - 16;           // knight centred on the middle head
        g.php[0] = 6; g.psh[0] = 0; g.pinv[0] = 0; g.btim = 8'd200;   // no shield, no shots                // no shooting meanwhile
        frames(3);
        #1 check(g.php[0] < 6,                     "walking into the middle head hurts");
        setup(2'd0);
        @(negedge clk);
        g.px[0] = 260 - 20 - 16; g.py[0] = 200 - 31 - 16;           // the left head
        g.php[0] = 6; g.psh[0] = 0; g.pinv[0] = 0; g.btim = 8'd200;   // no shield, no shots
        frames(3);
        #1 check(g.php[0] < 6,                     "walking into the left head hurts");

        // ---- speed: half that of The Ping
        setup(2'd0);
        @(negedge clk); g.px[0] = 560; g.py[0] = 300; g.btim = 8'd250;
        for (n = 0; n < 120; n = n + 1) begin heal; @(negedge clk); g.btim = 8'd250; frame; end
        moved_h = g.bx_b - 260;
        setup(2'd1);
        @(negedge clk); g.px[0] = 560; g.py[0] = 300; g.btim = 8'd250;
        for (n = 0; n < 120; n = n + 1) begin heal; @(negedge clk); g.btim = 8'd250; frame; end
        moved_g = g.bx_b - 260;
        $display("      in 120 frames: Hydra moved %0d px, The Ping %0d px", moved_h, moved_g);
        check(moved_h > 0 && moved_h * 2 <= moved_g + 2, "the Hydra moves at half the speed");

        if (fails == 0) $display("ALL CHECKS PASSED"); else $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
