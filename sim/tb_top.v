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

    // ---------------- gameplay recorder (+record) ----------------
    // Every 2nd frame is written as raw RGB24 to sim/out/rec.rgb (640x480), and the
    // speaker (PWM duty) as 16-bit samples at 25 MHz / 525 = 47619 Hz to sim/out/rec.pcm,
    // so 30-ish fps video and sound stay in sync (VGA runs at 59.52 frames/s).
    integer rec_fd = 0, aud_fd = 0, rec_line = -1, rec_pix = 0, rec_fr = 0, aud_n = 0, aud_hi = 0, aud_s;
    reg     rec_on = 0, rec_arm = 0, rec_hp = 1, rec_vp = 1;
    always @(posedge clk) begin
        if (rec_on) begin
            // same placement as vga_to_png.py: after the VSYNC pulse, line starts are
            // HSYNC rising edges; skip 32 of them, then 48 pixels into each line
            if (rec_vp && !vs) begin rec_arm = 0; rec_line = -1; rec_fr = rec_fr + 1; end
            else if (vs && !rec_arm) rec_arm = 1;
            else if (rec_arm && hs && !rec_hp) begin rec_line = rec_line + 1; rec_pix = 0; end
            else rec_pix = rec_pix + 1;
            if (rec_fr[0] == 0 && rec_fr > 0 && rec_line >= 32 && rec_line < 32 + 480 && rec_pix >= 48 && rec_pix < 48 + 640)
                $fwrite(rec_fd, "%c%c%c", {r, r}, {g, g}, {b, b});
            aud_hi = aud_hi + (dut.u_audio.out_high ? 1 : 0);
            aud_n  = aud_n + 1;
            if (aud_n == 525) begin
                aud_s = (aud_hi * 20000) / 525 - 10000;
                $fwrite(aud_fd, "%c%c", aud_s[7:0], aud_s[15:8]);
                aud_n = 0; aud_hi = 0;
            end
        end
        rec_hp = hs; rec_vp = vs;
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

    // P2 for the recording: shoot while enemies are around, keep near P1
    integer rec_n, rec_part, p2x, p2y, p2tx, p2ty, p2t = 0;
    reg [6:0] p2c = 0;
    task p2_step;
        begin
            p2t = p2t + 1;
            p2x = dut.u_game.px[1]; p2y = dut.u_game.py[1];
            p2tx = dut.u_game.px[0] + (((p2t % 200) < 100) ? -56 : 56);
            p2ty = dut.u_game.py[0] + (((p2t % 140) < 70) ? -24 : 24);
            p2c = 0;
            p2c[4] = !dut.u_game.room_clear;                  // fire
            p2c[3] = p2tx > p2x + 6; p2c[2] = p2tx < p2x - 6;  // right / left
            p2c[1] = p2ty > p2y + 6; p2c[0] = p2ty < p2y - 6;  // down / up
            force dut.kb_p2 = p2c;
        end
    endtask


    wire [1:0]  st    = dut.u_game.state;
    wire [15:0] score = dut.u_game.score;
    wire [2:0]  room  = dut.u_game.room_idx;

    integer t, opened, x0, y0, x1, y1, shots = 0;
    always @(posedge clk) if (dut.u_game.ev_shoot) shots = shots + 1;
    initial begin
        $display("Peepat Knight system simulation");
        sw[1] = 1;                           // auto-aim on

        if ($test$plusargs("record")) begin
            // 2-player gameplay video: P1 = the usual bot, P2 = a simple bot that shoots
            // and stays near P1. Writes sim/out/rec<part>.rgb / .pcm.
            //   +part=1 : title, then the first rooms; the players start a few EXP short
            //             of LV2, so their own kills level them up on camera
            //   +part=2 : straight to room 1-3 at LV2 a few EXP short of LV3, then the boss
            // Demo shortcuts (hierarchical writes, not part of the game): the EXP head
            // start, the jump to room 1-3, a level-3 fire staff for P1 in part 2, and HP
            // topped up when it gets low so the bots do not die before the end.
            if (!$value$plusargs("frames=%d", rec_n)) rec_n = 1300;
            if (!$value$plusargs("part=%d", rec_part)) rec_part = 1;
            sw[0] = 1;
            rec_fd = $fopen($sformatf("sim/out/rec%0d.rgb", rec_part), "wb");
            aud_fd = $fopen($sformatf("sim/out/rec%0d.pcm", rec_part), "wb");
            #400 rst_n = 1;
            wait_frames(2);
            if (rec_part >= 3) begin
                // README clips: 3 = title + outdoor field, 4 = room 1114, 5 = The Ping,
                // 6 = Pelt, 7 = the CPE Hydra (the boss is dropped into the arena; its HP is cut below
                // half part-way through so the angry face shows)
                if (rec_part == 3) begin rec_on = 1; wait_frames(70); end
                btnc = 1; wait_frames(3); btnc = 0; wait_frames((rec_part == 3) ? 3 : 20);
                @(negedge clk);
                for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
                dut.u_game.px[0] = 10'd280; dut.u_game.py[0] = 10'd384;
                dut.u_game.px[1] = 10'd340; dut.u_game.py[1] = 10'd384;
                if (rec_part <= 4) begin
                    dut.u_game.room_pic_r = (rec_part == 3) ? 3'd6 : 3'd7;
                    dut.u_game.spawn_left = 4'd7; dut.u_game.spawn_tries = 0; dut.u_game.waves_left = 2'd1;
                    dut.u_game.exp_p0 = 8'd22; dut.u_game.exp_p1 = 8'd23;
                end else begin
                    dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
                    dut.u_game.room_pic_r = 3'd5;
                    dut.u_game.pform[0] = 3'd1; dut.u_game.pform[1] = 3'd1;
                    dut.u_game.exp_p0 = 8'd96; dut.u_game.exp_p1 = 8'd97;
                    dut.u_game.pw1[0] = 3'd4; dut.u_game.pl1[0] = 2'd2; dut.u_game.pslot[0] = 1'b1;
                    dut.u_game.balive = 1; dut.u_game.boss_k = (rec_part == 5) ? 2'd1 : (rec_part == 6) ? 2'd2 : 2'd0;
                    dut.u_game.floor_n = (rec_part == 5) ? 4'd1 : (rec_part == 6) ? 4'd2 : 4'd3;   // the HUD shows the boss's floor
                    dut.u_game.bx_b = 288; dut.u_game.by_b = (rec_part == 5) ? 10'd130 : (rec_part == 6) ? 10'd140 : 10'd160;
                    dut.u_game.bhp = 200; dut.u_game.bmax = 200;
                    dut.u_game.bintro = 0; dut.u_game.bpat = 0; dut.u_game.btim = 10; dut.u_game.bcnt = 0;
                    dut.u_game.room_type = 2'd3;  dut.u_game.room_clear = 0;   // a boss room: doors sealed
                    dut.u_game.door_state = 8'd0; dut.u_game.room_idx = 3'd4;
                end
                rec_on = 1;
            end else if (rec_part == 1) begin
                rec_on = 1;
                wait_frames(90);                               // title screen
                btnc = 1; wait_frames(3); btnc = 0;
                @(negedge clk); dut.u_game.exp_p0 = 8'd22; dut.u_game.exp_p1 = 8'd23;
            end else begin
                btnc = 1; wait_frames(3); btnc = 0; wait_frames(30);
                @(negedge clk);
                dut.u_game.room_idx = 3'd3; dut.u_game.door_dest = 8'hFF;
                dut.u_game.pform[0] = 3'd1; dut.u_game.pform[1] = 3'd1;
                dut.u_game.exp_p0 = 8'd96; dut.u_game.exp_p1 = 8'd97;
                dut.u_game.pw1[0] = 3'd4; dut.u_game.pl1[0] = 2'd2; dut.u_game.pslot[0] = 1'b1;
                wait_frames(1);
                rec_on = 1;
            end
            t = 0;
            while (t < rec_n) begin
                @(negedge clk);
                if (dut.u_game.php[0] < 3) dut.u_game.php[0] = 3;
                if (dut.u_game.php[1] < 3) dut.u_game.php[1] = 3;
                if (rec_part >= 5 && t == rec_n / 2 && dut.u_game.bhp > 90) dut.u_game.bhp = 90;
                if (rec_part >= 5 && dut.u_game.bhp < 30) dut.u_game.bhp = 30;   // keep the boss up for the clip
                bot_step; p2_step;
                wait_frames(1); t = t + 1;
                if (t % 100 == 0) $display("  part %0d frame %0d / %0d  room %0d pic %0d  exp %0d/%0d  lv %0d/%0d  boss %0d hp %0d  score %h",
                                           rec_part, t, rec_n, room, dut.u_game.room_pic, dut.u_game.exp_p0, dut.u_game.exp_p1,
                                           dut.u_game.pform[0], dut.u_game.pform[1], dut.u_game.balive, dut.u_game.bhp, score);
                if (t % 100 == 0) $fflush;
                // part 2 ends a few seconds after the boss falls
                if (rec_part == 2 && room == 4 && !dut.u_game.balive && t > 200 && rec_n - t > 240) rec_n = t + 240;
            end
            rec_on = 0; $fclose(rec_fd); $fclose(aud_fd);
        end else if ($test$plusargs("twoplayer")) begin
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
            shots = 0; kb_press(0, 8'h29); wait_frames(30); kb_release(0, 8'h29);
            check(shots > 0, "P1 fires with SPACE");
            capture(frame + 40);
            wait_frames(42);
            // separate levels: P1 has 25 EXP (LV2, level-up face + shop jacket), P2 only 7 (still LV1)
            @(negedge clk); dut.u_game.exp_p0 = 8'd25; dut.u_game.exp_p1 = 8'd7;
            capture(frame + 12);
            wait_frames(14);
            check(dut.u_game.pform[0] == 1 && dut.u_game.pform[1] == 0, "P1 levels up alone, P2 stays LV1");
            // P2's own face for each level: LV2 (frame 330) and LV3 (frame 420)
            @(negedge clk); dut.u_game.exp_p1 = 8'd25; dut.u_game.php[0] = 6; dut.u_game.php[1] = 6;
            wait_frames(70);  capture(frame + 16); wait_frames(18);
            check(dut.u_game.pform[1] == 1, "P2 reaches LV2 (his LV2 face)");
            @(negedge clk); dut.u_game.exp_p1 = 8'd100; dut.u_game.php[0] = 6; dut.u_game.php[1] = 6;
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
            dut.u_game.room_pic_r = 4'd3;                                     // room 1119
            dut.u_game.px[0] = 10'd320; dut.u_game.py[0] = 10'd384;          // a free spot in it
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
            check(dut.u_game.boss_k == 2'd1,             "floor 1's boss is The Ping");
            check(dut.u_game.room_pic == 3'd5,           "the boss is fought in the open arena (picture 5)");
            capture(frame + 60);
            t = 0;
            while (dut.u_game.balive && st == 1 && t < 3000) begin
                @(negedge clk); dut.u_game.pinv[0] = 6'd2; dut.u_game.pen[0] = 8'd200;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 120 || t == 200 || t == 280 || t == 360) capture(frame + 1);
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
                if (t == 20) dut.u_game.exp_p0 = 8'd25;
                if (t == 160) dut.u_game.exp_p0 = 8'd100;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 30 || t == 120 || t == 175 || t == 260) capture(frame + 1);
            end
            check(dut.u_game.pform[0] == 2, "the hero reached LV3 (graduation gown)");
            check(dut.u_game.room_clear, "all five component types beaten");
            $display("      cleared after %0d frames, score %h", t, score);
        end else if ($test$plusargs("golemshow")) begin
            // screenshots of The Ping's three attacks (put straight into the first room)
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(5);
            @(negedge clk);
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.room_pic_r = 3'd5;                     // the boss arena
            dut.u_game.px[0] = 300; dut.u_game.py[0] = 400;
            dut.u_game.balive = 1; dut.u_game.boss_k = 1; dut.u_game.bx_b = 288; dut.u_game.by_b = 130;
            dut.u_game.bhp = 150; dut.u_game.bmax = 150;
            dut.u_game.bintro = 0; dut.u_game.bpat = 0; dut.u_game.btim = 10; dut.u_game.bcnt = 0;
            t = 0;
            while (t < 330) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6; dut.u_game.pinv[0] = 0;
                if (t % 50 == 0) btnl = !btnl;
                wait_frames(1); t = t + 1;
                if (t == 140) dut.u_game.bhp = 60;    // below half HP: the angry face
                if (t == 22 || t == 60 || t == 130 || t == 150 || t == 200 || t == 250 || t == 300) capture(frame + 1);
            end
            btnl = 0;
        end else if ($test$plusargs("profshow")) begin
            // screenshots of Pelt's attacks in the boss arena (void orbs, well, crush)
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(5);
            @(negedge clk);
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.room_pic_r = 3'd5;
            dut.u_game.px[0] = 300; dut.u_game.py[0] = 390;
            dut.u_game.balive = 1; dut.u_game.boss_k = 2; dut.u_game.bx_b = 288; dut.u_game.by_b = 140;
            dut.u_game.bhp = 200; dut.u_game.bmax = 200;
            dut.u_game.bintro = 0; dut.u_game.bpat = 0; dut.u_game.btim = 10; dut.u_game.bcnt = 0;
            t = 0;
            while (t < 420) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6; dut.u_game.pinv[0] = 0;
                if (t % 60 == 0) btnl = !btnl;
                wait_frames(1); t = t + 1;
                if (t == 200) dut.u_game.bhp = 80;   // below half HP: the TA gets angry
                if (t == 40 || t == 90 || t == 175 || t == 230 || t == 290 || t == 345 || t == 400) capture(frame + 1);
            end
            btnl = 0;
        end else if ($test$plusargs("monsters2")) begin
            // the seven new circuit / digital monsters in one room (NAND, D flip-flop, 7-segment,
            // MUX, diode, battery, transistor): screenshots, then the bot clears the room
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0;
            wait_frames(45);
            @(negedge clk);
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            for (t = 0; t < 7; t = t + 1) begin
                dut.u_game.ealive[t] = 1; dut.u_game.espawn[t] = 0;
                dut.u_game.etype[t]  = 5 + t;
                dut.u_game.ehp[t]    = 6;
                dut.u_game.ecd[t]    = 40 + 9 * t;
                dut.u_game.ed16[t]   = 0;
                dut.u_game.ex[t]     = 40 + 82 * t; dut.u_game.ey[t] = 400;
            end
            wait_frames(2);
            capture(frame + 1);
            wait_frames(3);
            t = 0;
            while (!dut.u_game.room_clear && st == 1 && t < 3000) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 25 || t == 60 || t == 140) capture(frame + 1);
            end
            check(dut.u_game.room_clear, "all seven new monster types beaten");
            $display("      cleared after %0d frames, score %h", t, score);
        end else if ($test$plusargs("gap")) begin
            // screenshot: the hero walking between the chair rows of room 1119 (Digital Classroom)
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
        end else if ($test$plusargs("hydrashow")) begin
            // screenshots: The CPE Hydra (floor 3+) with its three photo heads, at full HP and
            // below half HP (The Ping's and Pelt's heads turn angry)
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(5);
            @(negedge clk);
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.room_pic_r = 4'd5; dut.u_game.room_type = 2'd3; dut.u_game.room_clear = 0;
            dut.u_game.door_state = 8'd0; dut.u_game.room_idx = 3'd4; dut.u_game.floor_n = 4'd3;
            dut.u_game.px[0] = 10'd300; dut.u_game.py[0] = 10'd380;
            dut.u_game.balive = 1; dut.u_game.boss_k = 2'd0;
            dut.u_game.bx_b = 288; dut.u_game.by_b = 10'd160;
            dut.u_game.bhp = 200; dut.u_game.bmax = 200;
            dut.u_game.bintro = 0; dut.u_game.bpat = 0; dut.u_game.btim = 30; dut.u_game.bcnt = 0;
            t = 0;
            while (t < 120) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6; dut.u_game.bhp = (t < 60) ? 8'd200 : 8'd80;
                wait_frames(1); t = t + 1;
                if (t == 40 || t == 56 || t == 90 || t == 100) capture(frame + 1);
            end
            check(dut.u_game.boss_k == 2'd0 && dut.u_game.balive, "the Hydra is up");
        end else if ($test$plusargs("menu")) begin
            // guns held up / down, the wide bottom door with its big icon, the doorway assist,
            // the ESC pause menu (resume, controls page, back to the title) and the title Hydra
            sw[0] = 1;
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(3);
            @(negedge clk);
            dut.u_game.room_pic_r = 4'd7;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.room_clear = 1; dut.u_game.door_state = 8'b0010_0000; dut.u_game.door_dest = 8'b0001_0000;
            dut.u_game.px[0] = 10'd200; dut.u_game.py[0] = 10'd330; dut.u_game.pw0[0] = 3'd3; dut.u_game.pdir[0] = 4'd4;
            dut.u_game.px[1] = 10'd420; dut.u_game.py[1] = 10'd330; dut.u_game.pw0[1] = 3'd2; dut.u_game.pdir[1] = 4'd12;
            dut.u_game.pleft[0] = 0; dut.u_game.pleft[1] = 0;
            wait_frames(1);
            capture(frame + 1);
            wait_frames(2);
            check(1, "guns up / down, wide door screenshot");
            // doorway assist: P1 walks straight down from x 250 and still goes through the door
            @(negedge clk);
            dut.u_game.px[0] = 10'd250; dut.u_game.py[0] = 10'd380; dut.u_game.px[1] = 10'd420; dut.u_game.py[1] = 10'd200;
            t = dut.u_game.room_idx;
            btnd = 1;
            wait_frames(40);
            btnd = 0;
            check(dut.u_game.room_idx != t, "walking down near the door leads through it");
            wait_frames(3);
            // ESC opens the menu, the game stops
            kb_press(0, 8'h76); wait_frames(2); kb_release(0, 8'h76); wait_frames(2);
            check(dut.menu_on && dut.u_menu.sel == 0, "ESC opens the pause menu on RESUME");
            t = dut.u_game.px[0];
            btnr = 1; wait_frames(5); btnr = 0;
            check(dut.u_game.px[0] == t, "the game is frozen under the menu");
            capture(frame + 1);
            wait_frames(2);
            // S moves down to CONTROLS, SPACE opens the controls page
            kb_press(0, 8'h1B); wait_frames(2); kb_release(0, 8'h1B); wait_frames(2);
            check(dut.u_menu.sel == 1, "S moves the cursor to CONTROLS");
            kb_press(0, 8'h29); wait_frames(2); kb_release(0, 8'h29); wait_frames(2);
            check(dut.menu_on && dut.menu_page, "FIRE opens the controls page");
            capture(frame + 1);
            wait_frames(2);
            // ESC: back to the menu; ESC again: back to the game
            kb_press(0, 8'h76); wait_frames(2); kb_release(0, 8'h76); wait_frames(2);
            check(dut.menu_on && !dut.menu_page, "ESC goes back from the controls page");
            kb_press(0, 8'h76); wait_frames(2); kb_release(0, 8'h76); wait_frames(3);
            btnr = 1; wait_frames(5); btnr = 0;
            check(!dut.menu_on && dut.u_game.state == 2'd1 && dut.u_game.px[0] != t, "ESC on the menu resumes the game");
            // ESC, BTND twice -> MAIN MENU, BTNC -> title screen
            kb_press(0, 8'h76); wait_frames(2); kb_release(0, 8'h76); wait_frames(2);
            btnd = 1; wait_frames(2); btnd = 0; wait_frames(2);
            btnd = 1; wait_frames(2); btnd = 0; wait_frames(2);
            check(dut.u_menu.sel == 2, "the board buttons move the cursor to MAIN MENU");
            @(negedge clk); dut.u_game.exp_p0 = 8'd40; dut.u_game.exp_p1 = 8'd110;   // LV2 / LV3 when leaving
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(4);
            check(dut.u_game.state == 2'd0 && !dut.menu_on, "MAIN MENU goes back to the title screen");
            wait_frames(2);
            check(dut.u_game.state == 2'd0, "holding FIRE does not restart at once");
            capture(frame + 1);
            wait_frames(2);
            // a new game starts again from LV1 with no EXP
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(6);
            check(dut.u_game.state == 2'd1 && dut.u_game.exp_p0 == 0 && dut.u_game.exp_p1 == 0 &&
                  dut.u_game.pform[0] == 0 && dut.u_game.pform[1] == 0, "a new game starts at LV1 with 0 EXP");
        end else if ($test$plusargs("arsenal")) begin
            // screenshot: the six CPE / KMUTT weapons on the floor, their bullets in the air,
            // and the knights holding two of them
            sw[0] = 1;
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(3);
            @(negedge clk);
            dut.u_game.room_pic_r = 4'd5;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.px[0] = 10'd120; dut.u_game.py[0] = 10'd150; dut.u_game.pw0[0] = 3'd1;
            dut.u_game.px[1] = 10'd480; dut.u_game.py[1] = 10'd150; dut.u_game.pw0[1] = 3'd3;
            for (t = 0; t < 6; t = t + 1) begin
                dut.u_game.ialv[t] = 1; dut.u_game.itype[t] = 3'd4; dut.u_game.idata[t] = t;
                dut.u_game.ix[t] = 10'd72 + 10'd88 * t; dut.u_game.iy[t] = 10'd250; dut.u_game.ilock[t] = 7'd127;
            end
            for (t = 0; t < 18; t = t + 1) begin
                dut.u_game.balv[t] = 1; dut.u_game.bkind[t] = t / 3; dut.u_game.bspd[t] = 0;
                dut.u_game.bdir[t] = 4'd4; dut.u_game.blife[t] = 6'd63; dut.u_game.bown[t] = 0; dut.u_game.bdmg[t] = 0;
                dut.u_game.bxq[t] = {10'd80 + 10'd88 * (t / 3) + 10'd16 * (t % 3), 2'b0};
                dut.u_game.byq[t] = {10'd330 + 10'd14 * (t % 3), 2'b0};
            end
            wait_frames(1);
            capture(frame + 1);
            check(1, "arsenal screenshot");
            wait_frames(3);
        end else if ($test$plusargs("revive")) begin
            // screenshots: P2 has fallen (grey), P1 stands next to him and the revive bar fills
            sw[0] = 1;
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(3);
            @(negedge clk);
            dut.u_game.room_pic_r = 4'd7;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 0; dut.u_game.waves_left = 0;
            dut.u_game.px[0] = 10'd160; dut.u_game.py[0] = 10'd380;
            dut.u_game.px[1] = 10'd300; dut.u_game.py[1] = 10'd370;
            dut.u_game.php[1] = 0; dut.u_game.palive[1] = 0;
            wait_frames(20);
            capture(frame + 1);                                   // fallen, bar empty and blinking
            check(dut.u_game.p_down_flat == 2'b10, "P2 lies there, fallen");
            // P1 walks over to him
            btnr = 1; t = 0;
            while (dut.u_game.px[0] + 10'd24 < dut.u_game.px[1] && t < 200) begin wait_frames(1); t = t + 1; end
            btnr = 0;
            t = 0;
            while (!dut.u_game.palive[1] && t < 200) begin
                wait_frames(1); t = t + 1;
                if (t == 60) capture(frame + 1);                  // bar half full
            end
            check(dut.u_game.palive[1] && dut.u_game.php[1] == 3, "P2 is revived with half HP");
            wait_frames(10);
            capture(frame + 1);
        end else if ($test$plusargs("lab")) begin
            // screenshot: a fight in the computer lab (picture 8)
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            @(negedge clk);
            dut.u_game.room_pic_r = 4'd8;
            dut.u_game.px[0] = 10'd288; dut.u_game.py[0] = 10'd384;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 4'd6; dut.u_game.spawn_tries = 0;
            t = 0;
            while (t < 140) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 130) capture(frame + 1);
            end
            check(st == 1, "fighting in the computer lab");
            // the front desk of the middle column stops a knight walking up into it
            @(negedge clk); dut.u_game.px[0] = 10'd280; dut.u_game.py[0] = 10'd345;
            btnr = 0; btnl = 0; btnd = 0; btnu = 1;
            wait_frames(30); btnu = 0;
            check(dut.u_game.py[0] >= 10'd320, "the desks block the way");
            wait_frames(2);
        end else if ($test$plusargs("seminar")) begin
            // screenshot: a fight in room 1114 (picture 7)
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            @(negedge clk);
            dut.u_game.room_pic_r = 3'd7;
            dut.u_game.px[0] = 10'd288; dut.u_game.py[0] = 10'd384;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 4'd6; dut.u_game.spawn_tries = 0;
            t = 0;
            while (t < 140) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 130) capture(frame + 1);
            end
            check(st == 1, "fighting in room 1114");
            // the middle table stops a knight walking up into it
            @(negedge clk); dut.u_game.px[0] = 10'd306; dut.u_game.py[0] = 10'd300;
            btnr = 0; btnl = 0; btnd = 0; btnu = 1;
            wait_frames(30); btnu = 0;
            check(dut.u_game.py[0] >= 10'd250, "the middle table blocks the way");
            wait_frames(2);
        end else if ($test$plusargs("field")) begin
            // screenshot: a fight on the outdoor field (picture 6), two players
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            @(negedge clk);
            dut.u_game.room_pic_r = 3'd6;
            dut.u_game.px[0] = 10'd288; dut.u_game.py[0] = 10'd384;
            for (t = 0; t < 8; t = t + 1) dut.u_game.ealive[t] = 0;
            dut.u_game.spawn_left = 4'd6; dut.u_game.spawn_tries = 0;
            t = 0;
            while (t < 140) begin
                @(negedge clk); dut.u_game.php[0] = 3'd6;
                bot_step; wait_frames(1); t = t + 1;
                if (t == 130) capture(frame + 1);
            end
            check(st == 1, "fighting on the outdoor field");
            // the stage and the slanting fence stop a knight
            @(negedge clk); dut.u_game.px[0] = 10'd304; dut.u_game.py[0] = 10'd200;
            btnr = 0; btnl = 0; btnd = 0; btnu = 1;
            wait_frames(30); btnu = 0;
            check(dut.u_game.py[0] >= 10'd170, "the stage blocks the way north");
            wait_frames(2);
        end else if ($test$plusargs("club")) begin
            // screenshot: a fight in the Common Room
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
            check(st == 1, "fighting in the Common Room");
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
