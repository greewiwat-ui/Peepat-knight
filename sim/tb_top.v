// tb_top: whole-system simulation of Peepat Knight.
//
// A small bot (sim/bot.vh) plays 1-player mode with auto-aim. Selected frames
// of the VGA output are written to sim/out/frame_NNN.txt; sim/vga_to_png.py
// rebuilds the picture from HSYNC/VSYNC timing, which also checks that the
// sync pulses and the colour data are lined up correctly.
//
// Self-checks print PASS / FAIL lines.
//   default    : title -> start -> room 1 cleared -> exits open -> into room 2
//   +twoplayer : a 2-player game starts with both knights
//   +gameover  : standing still gets the knight killed -> game over -> title
//   +boss      : (with test shortcuts) boss room -> boss defeated -> chest & portal -> floor 2
//
// Run (from the project root):
//   sim/run_all.sh   (builds this testbench with Verilator: --binary --timing -DSIM -Isim)

`timescale 1ns/1ps
module tb_top;
    reg clk = 0;
    always #20 clk = ~clk;            // 25 MHz (clk_gen passes it straight through in SIM)

    reg        rst_n = 0;
    reg        btnc = 0, btnu = 0, btnd = 0, btnl = 0, btnr = 0;
    reg [15:0] sw = 16'h0000;
    `include "kbd.vh"

    wire [3:0] r, g, b;
    wire       hs, vs;

    top #(.DEBOUNCE_CYCLES(4)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(rst_n),
        .BTNC(btnc), .BTNU(btnu), .BTND(btnd), .BTNL(btnl), .BTNR(btnr), .SW(sw),
        .LED(), .LED16_R(), .LED16_G(), .LED16_B(), .LED17_R(), .LED17_G(), .LED17_B(),
        .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(), .AN(),
        .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
        .AUD_PWM(), .AUD_SD(),
        .PS2_CLK(ps2c), .PS2_DATA(ps2d)
    );

    // ---------------- frame counter (on VSYNC falling edge) ----------------
    integer frame = 0;
    reg vs_prev = 1;
    always @(posedge clk) begin
        vs_prev <= vs;
        if (vs_prev && !vs) frame = frame + 1;
    end

    // ---------------- frame capture ----------------
    integer fd = 0;
    integer capture_frame = -1;
    task capture(input integer f);
        capture_frame = f;
    endtask
    always @(posedge clk) begin
        if (vs_prev && !vs) begin
            if (fd != 0) begin $fclose(fd); fd = 0; end
            if (frame == capture_frame)
                fd = $fopen($sformatf("sim/out/frame_%03d.txt", frame), "w");
        end
        if (fd != 0) $fdisplay(fd, "%0d %0d %h%h%h", hs, vs, r, g, b);
    end

    task wait_frames(input integer n);
        integer target;
        begin
            target = frame + n;
            while (frame < target) @(posedge clk);
        end
    endtask

    integer fails = 0;
    task check(input cond, input [8*48-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    `include "bot.vh"

    wire [1:0]  st    = dut.u_game.state;
    wire [15:0] score = dut.u_game.score;
    wire [2:0]  room  = dut.u_game.room_idx;

    integer t, opened, x0, y0, x1, y1, shots = 0;
    always @(posedge clk) if (dut.u_game.ev_shoot) shots = shots + 1;
    initial begin
        $display("Peepat Knight system simulation");
        sw[1] = 1;                           // auto-aim on

        if ($test$plusargs("twoplayer")) begin
            sw[0] = 1;
            #400 rst_n = 1;
            wait_frames(3);
            // both players use the keyboard: P1 = WASD/SPACE, P2 = arrows + "/" or numpad
            kb_press(0, 8'h29); wait_frames(2); kb_release(0, 8'h29);      // SPACE starts
            wait_frames(2);
            check(st == 1 && dut.u_game.two_p,         "2-player game starts from the keyboard");
            check(dut.u_game.palive[1] == 1,           "player 2 is in the game");
            wait_frames(40);                           // room intro
            x0 = dut.u_game.px[0]; y0 = dut.u_game.py[0];
            x1 = dut.u_game.px[1]; y1 = dut.u_game.py[1];
            kb_press(0, 8'h23); kb_press(0, 8'h1B);    // P1: D + S  (right + down)
            kb_press(1, 8'h6B); kb_press(1, 8'h75);    // P2: LEFT + UP arrows
            wait_frames(12);
            check(dut.u_game.px[0] > x0 && dut.u_game.py[0] > y0, "P1 moves right-down with D + S");
            check(dut.u_game.px[1] < x1 && dut.u_game.py[1] < y1, "P2 moves left-up with the arrow keys");
            kb_release(0, 8'h23); kb_release(0, 8'h1B);
            kb_release(1, 8'h6B); kb_release(1, 8'h75);
            // P2 fires with "/" (keyboards without a numpad), then with numpad 1
            shots = 0; kb_press(0, 8'h4A); wait_frames(30); kb_release(0, 8'h4A);
            check(shots > 0, "P2 fires with the / key");
            wait_frames(20);
            shots = 0; kb_press(0, 8'h69); wait_frames(30); kb_release(0, 8'h69);
            check(shots > 0, "P2 fires with numpad 1");
            wait_frames(20);
            shots = 0; kb_press(0, 8'h5A); wait_frames(30); kb_release(0, 8'h5A);
            check(shots > 0, "P1 fires with ENTER");
            capture(frame + 40);
            wait_frames(42);
            // separate levels: P1 has 12 EXP (LV2, level-up face + shop jacket), P2 only 7 (still LV1)
            @(negedge clk); dut.u_game.exp_p0 = 8'd12; dut.u_game.exp_p1 = 8'd7;
            capture(frame + 12);
            wait_frames(14);
            check(dut.u_game.pform[0] == 1 && dut.u_game.pform[1] == 0, "P1 levels up alone, P2 stays LV1");
            // P2's own face for each level: LV2 (frame 330) and LV3 (frame 420)
            @(negedge clk); dut.u_game.exp_p1 = 8'd12; dut.u_game.php[0] = 6; dut.u_game.php[1] = 6;
            wait_frames(70);  capture(frame + 16); wait_frames(18);
            check(dut.u_game.pform[1] == 1, "P2 reaches LV2 (his LV2 face)");
            @(negedge clk); dut.u_game.exp_p1 = 8'd60; dut.u_game.php[0] = 6; dut.u_game.php[1] = 6;
            wait_frames(70);  capture(frame + 16); wait_frames(18);
            check(dut.u_game.pform[1] == 2, "P2 reaches LV3 (his LV3 face)");
        end else if ($test$plusargs("boss")) begin
            // ---------- boss, chest and portal test ----------
            // Test shortcuts (hierarchical writes, not part of the game):
            // jump to room 1-3 (the last room before the boss), give the hero a
            // level-3 fire staff and keep him invincible so the bot can finish the boss.
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(40);
            @(negedge clk);
            dut.u_game.room_idx = 3'd3; dut.u_game.door_dest = 8'hFF;
            dut.u_game.px[0] = 10'd320; dut.u_game.py[0] = 10'd384;          // a free spot in the meeting room
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.pw1[0] = 3'd4; dut.u_game.pl1[0] = 2'd2; dut.u_game.pslot[0] = 1'b1;
            t = 0;
            while (room != 4 && st == 1 && t < 2500) begin
                @(negedge clk); dut.u_game.pinv[0] = 6'd2; dut.u_game.pen[0] = 8'd200;
                bot_step; wait_frames(1); t = t + 1;
                if (t % 100 == 0) $display("      t=%0d room %0d clear %0d pos (%0d,%0d) doors %b enemies %b spawn_left %0d",
                    t, room, dut.u_game.room_clear, dut.u_game.px[0], dut.u_game.py[0], dut.u_game.door_state,
                    {dut.u_game.ealive[7], dut.u_game.ealive[6], dut.u_game.ealive[5], dut.u_game.ealive[4],
                     dut.u_game.ealive[3], dut.u_game.ealive[2], dut.u_game.ealive[1], dut.u_game.ealive[0]},
                    dut.u_game.spawn_left);
            end
            check(room == 4 && dut.u_game.room_type == 3, "doors after room 1-3 lead to the boss");
            check(dut.u_game.balive,                     "the boss appears");
            capture(frame + 60);
            t = 0;
            while (dut.u_game.balive && st == 1 && t < 3000) begin
                @(negedge clk); dut.u_game.pinv[0] = 6'd2; dut.u_game.pen[0] = 8'd200;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 200) capture(frame + 1);
            end
            check(!dut.u_game.balive, "the boss is defeated");
            $display("      boss defeated after %0d frames", t);
            wait_frames(3);
            capture(frame + 2);
            // the portal appears as soon as there is a free item slot (orbs may fill them for a moment)
            opened = 0; x0 = 0;
            while (opened == 0 && x0 < 120 && dut.u_game.floor_n == 1) begin
                for (t = 0; t < 8; t = t + 1)
                    if (dut.u_game.ialv[t] && dut.u_game.itype[t] == 7) opened = opened + 1;
                if (opened == 0) begin wait_frames(1); x0 = x0 + 1; end
            end
            // (the bot may step on it the moment it appears and already be on floor 2)
            check(opened == 1 || dut.u_game.floor_n == 2, "a portal appears");
            t = 0;
            while (dut.u_game.floor_n == 1 && st == 1 && t < 1500) begin
                bot_step; wait_frames(1); t = t + 1;
                if (dut.u_game.banner_kind == 5 && dut.u_game.banner_t == 100) capture(frame + 1);
            end
            check(dut.u_game.floor_n == 2 && room == 1, "the portal leads to floor 2-1");
            $display("      weapons now %0d (lv %0d) / %0d (lv %0d)", dut.u_game.pw0[0], dut.u_game.pl0[0],
                     dut.u_game.pw1[0], dut.u_game.pl1[0]);
            capture(frame + 20);
            wait_frames(22);
        end else if ($test$plusargs("zoo")) begin
            // all five circuit-component enemies in one room: they show up, fight and can be beaten
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0;
            wait_frames(45);                                  // enemies summoned
            @(negedge clk);
            // one of each type in a line across the front of the classroom
            for (t = 0; t < 5; t = t + 1) begin
                dut.u_game.ealive[t] = 1; dut.u_game.espawn[t] = 0;
                dut.u_game.etype[t]  = t;
                dut.u_game.ehp[t]    = (t == 4) ? 12 : 5;
                dut.u_game.ex[t]     = 60 + 110 * t; dut.u_game.ey[t] = 400;
            end
            opened = 0;
            for (t = 0; t < 8; t = t + 1) if (dut.u_game.ealive[t]) opened = opened + 1;
            check(opened >= 5, "at least five enemies to show every type");
            wait_frames(2);
            capture(frame + 1);
            wait_frames(3);
            shots = 0; t = 0;
            while (!dut.u_game.room_clear && st == 1 && t < 3000) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6;          // (no blinking, so the captures show him)
                // level the hero up on the way to show all three outfits
                if (t == 20) dut.u_game.exp_p0 = 8'd12;
                if (t == 160) dut.u_game.exp_p0 = 8'd60;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 30 || t == 120 || t == 175 || t == 260) capture(frame + 1);
            end
            check(dut.u_game.pform[0] == 2, "the hero reached LV3 (graduation gown)");
            check(dut.u_game.room_clear, "all five component types beaten");
            $display("      cleared after %0d frames, score %h", t, score);
        end else if ($test$plusargs("gap")) begin
            // screenshot: the hero walking between the chair rows of the meeting room
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(5);
            @(negedge clk);
            dut.u_game.room_pic_r = 2'd3;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.px[0] = 10'd330; dut.u_game.py[0] = 10'd212;
            btnl = 1;
            for (t = 0; t < 70; t = t + 1) begin @(negedge clk); dut.u_game.php[0] = 3'd6; wait_frames(1); end
            check(dut.u_game.px[0] < 10'd270, "the hero walks into the chair row");
            capture(frame + 1);
            wait_frames(3);
            btnl = 0;
        end else if ($test$plusargs("club")) begin
            // screenshot: a fight in the club room
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            @(negedge clk);
            dut.u_game.room_pic_r = 3'd4;
            dut.u_game.px[0] = 10'd288; dut.u_game.py[0] = 10'd400;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 4'd5; dut.u_game.spawn_tries = 0;
            t = 0;
            while (t < 140) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 130) capture(frame + 1);
            end
            check(st == 1, "fighting in the club room");
            // and standing on the floor behind the big table
            @(negedge clk); dut.u_game.px[0] = 10'd330; dut.u_game.py[0] = 10'd176;
            btnr = 0; btnl = 0; btnu = 0; btnd = 0;
            wait_frames(3);
            capture(frame + 1);
            wait_frames(3);
        end else if ($test$plusargs("doors")) begin
            // screenshot: cleared rooms with all their doorways open (icon = what is behind)
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            for (t = 1; t <= 3; t = t + 1) begin
                @(negedge clk);
                dut.u_game.room_pic_r = t;
                for (x0 = 0; x0 < 8; x0 = x0 + 1) dut.u_game.ealive[x0] = 0;
                dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0; dut.u_game.room_clear = 1;
                dut.u_game.door_state = (t == 3) ? 8'b10_10_00_00 : 8'b10_10_10_00;
                dut.u_game.door_dest  = 8'b10_00_01_00;              // W shrine, S battle, E treasure
                dut.u_game.px[0] = 10'd300; dut.u_game.py[0] = (t == 1) ? 10'd264 : 10'd384;
                wait_frames(4);
                capture(frame + 1);
                wait_frames(3);
            end
            check(st == 1, "rooms with their doorways open");
        end else if ($test$plusargs("gameover")) begin
            sw[1] = 0;
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0;
            t = 0;
            while (st == 1 && t < 4000) begin wait_frames(1); t = t + 1; end
            check(st == 2,                       "knight loses all HP -> game over");
            check(dut.u_game.php[0] == 0,        "player 1 HP is 0");
            $display("      game over after %0d frames", t);
            capture(frame + 2);
            wait_frames(4);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            check(st == 0,                       "BTNC returns to the title screen");
        end else begin
            #400 rst_n = 1;
            capture(2);
            wait_frames(3);
            check(st == 0, "starts on the title screen");
            btnc = 1; wait_frames(2); btnc = 0;
            wait_frames(1);
            check(st == 1, "BTNC starts the game");
            check(dut.u_game.floor_n == 1 && room == 1, "floor 1, room 1");
            capture(frame + 25);                 // enemies being summoned
            t = 0;
            while (!dut.u_game.room_clear && st == 1 && t < 2000) begin
                bot_step; wait_frames(1); t = t + 1;
                if (t == 90) capture(frame + 1);  // fight
            end
            check(dut.u_game.room_clear, "room 1 cleared");
            $display("      room 1 cleared after %0d frames, score %h, HP %0d shield %0d energy %0d",
                     t, score, dut.u_game.php[0], dut.u_game.psh[0], dut.u_game.pen[0]);
            check(score != 0, "score increased");
            wait_frames(2);
            opened = 0;
            for (t = 0; t < 4; t = t + 1) if (dut.u_game.door_state[2*t +: 2] == 2) opened = opened + 1;
            check(opened >= 1, "at least one exit door opens");
            $display("      %0d exit(s) open, door states %b, destinations %b",
                     opened, dut.u_game.door_state, dut.u_game.door_dest);
            capture(frame + 3);
            t = 0;
            while (room == 1 && st == 1 && t < 1500) begin bot_step; wait_frames(1); t = t + 1; end
            check(room == 2, "walking through a door loads room 2");
            capture(frame + 30);
            for (t = 0; t < 32; t = t + 1) begin bot_step; wait_frames(1); end
            btnc = 0; btnu = 0; btnd = 0; btnl = 0; btnr = 0;
            $display("      score %h, room %0d type %0d, weapons %0d/%0d",
                     score, room, dut.u_game.room_type, dut.u_game.pw0[0], dut.u_game.pw1[0]);
        end
        if (fails == 0) $display("ALL CHECKS PASSED");
        else            $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
