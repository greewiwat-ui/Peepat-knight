// tb_demo: records the clips for the demo video, scene by scene.
//
//   +scene=main     title screen, switches, start, keyboard play, room clear (100 s)
//   +scene=weapons  the six weapons, then level 2 and level 3 (30 s)
//   +scene=rooms    a short look at seven rooms (20 s)
//   +scene=coop     two players on one keyboard, a fall and a revive (25 s)
//   +scene=boss     The Ping, Pelt and the CPE Hydra (40 s)
//   +scene=pause    the ESC pause menu and its controls page (15 s)
//   +scene=over     game over and back to the title (25 s)
//
// Every 2nd game frame is written to sim/demo/<scene>/fNNNNN.hex ($writememh, 3 hex digits RGB per pixel) (30 fps), and
// one line per written frame goes to sim/demo/<scene>/log.txt with what was
// pressed and what the board shows (LEDs, 7-segment, sound), for the overlay.
//
// Demo shortcuts (test only, not part of the game): the knight is healed when low,
// weapons / EXP / floors are set directly, waves are summoned again to keep a fight
// going, and rooms are switched directly in the rooms montage.
//
// Speed: frames that are not written skip their visible part, and written frames
// skip the horizontal blanking and most of the vertical blanking (after the game
// update has finished). Nothing in the design depends on the blanking length.
`timescale 1ns/1ps
module tb_demo;
    reg clk = 0;
    always #20 clk = ~clk;

    reg        rst_n = 0;
    reg        btnc = 0, btnu = 0, btnd = 0, btnl = 0, btnr = 0;
    reg [15:0] sw = 16'h0002;            // SW1 = auto-aim
    `include "kbd.vh"

    wire [3:0] r, g, b;
    wire       hs, vs;
    wire [15:0] led;

    top #(.DEBOUNCE_CYCLES(4)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(rst_n),
        .BTNC(btnc), .BTNU(btnu), .BTND(btnd), .BTNL(btnl), .BTNR(btnr), .SW(sw),
        .LED(led), .LED16_R(), .LED16_G(), .LED16_B(), .LED17_R(), .LED17_G(), .LED17_B(),
        .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(), .AN(),
        .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
        .AUD_PWM(), .AUD_SD(),
        .PS2_CLK(ps2c), .PS2_DATA(ps2d));

    // ---------------- keyboard: keys held, by index ----------------
    //  0 W  1 A  2 S  3 D  4 SPACE  5 E  6 LSHIFT  7 ESC
    //  8 UP 9 DOWN 10 LEFT 11 RIGHT 12 NUM1 13 NUM2 14 NUM3
    reg [15:0] keys = 0;
    function [8:0] kcode(input integer k);
        case (k)
            0: kcode = 9'h01D; 1: kcode = 9'h01C; 2: kcode = 9'h01B; 3: kcode = 9'h023;
            4: kcode = 9'h029; 5: kcode = 9'h024; 6: kcode = 9'h012; 7: kcode = 9'h076;
            8: kcode = 9'h175; 9: kcode = 9'h172; 10: kcode = 9'h16B; 11: kcode = 9'h174;
            12: kcode = 9'h069; 13: kcode = 9'h072; default: kcode = 9'h07A;
        endcase
    endfunction
    task kb_set(input [15:0] want);
        integer k; reg [8:0] c;
        begin
            for (k = 0; k < 15; k = k + 1)
                if (want[k] != keys[k]) begin
                    c = kcode(k);
                    if (want[k]) kb_press(c[8], c[7:0]); else kb_release(c[8], c[7:0]);
                    keys[k] = want[k];
                end
        end
    endtask

    // ---------------- frame bookkeeping, capture and fast skipping ----------------
    reg [9:0] x1, y1, x2, y2, x3, y3; reg a1, a2, a3;
    always @(posedge clk) begin
        x1 <= dut.vx; y1 <= dut.vy; a1 <= dut.vactive;
        x2 <= x1;     y2 <= y1;     a2 <= a1;
        x3 <= x2;     y3 <= y2;     a3 <= a2;
    end

    integer frame = 0, fd = 0, lfd = 0, recf = 0, rt = 0, every = 2;   // rt: time while recording, in 30 fps frames
    reg recording = 0, rec_draw = 0;
    string outdir;
    reg [11:0] fb [0:307199];
    integer fp = 0;
    reg dbg = 0;
    // sound events of each game frame (one-clock pulses), for the clip's sound track
    reg [9:0] evacc = 0;
    integer efd = 0;
    reg nohex = 0;
    always @(posedge clk) if (rst_n) begin
        evacc = evacc | {dut.ev_open, dut.ev_boom, dut.ev_power, dut.ev_over, dut.ev_clear,
                         dut.ev_hurt, dut.ev_kill, dut.ev_hit, dut.ev_shoot, dut.ev_start};
        if (a3 && rec_draw) begin fb[fp] = {r, g, b}; fp = fp + 1; end
        if (dut.u_sync.x == 10'd0 && dut.u_sync.y == 10'd480) begin
            frame = frame + 1;
            if (dbg && frame % 60 == 0) begin
                $display("frame %0d rt %0d st %0d floor %0d room %0d type %0d clear %0d pic %0d p0 %0d,%0d doors %h boss %0d hp %0d",
                         frame, rt, dut.u_game.state, dut.u_game.floor_n, dut.u_game.room_idx, dut.u_game.room_type,
                         dut.u_game.room_clear, dut.u_game.room_pic_r, dut.u_game.px[0], dut.u_game.py[0],
                         dut.u_game.door_state, dut.u_game.balive, dut.u_game.bhp);
                $fflush;
            end
            if (recording && evacc != 0) $fwrite(efd, "%0d %h\n", recf, evacc);
            evacc = 0;
            if (rec_draw) begin
                if (!nohex) $writememh($sformatf("%0s/f%05d.hex", outdir, recf / 2 - 1), fb);
                // t keys btns sw led state clear score floor room flash sound two_p php0 php1 menu
                $fwrite(lfd, "%0d %h %0d%0d%0d%0d%0d %h %h %0d %0d %h %0d %0d %0d %0d %0d %0d %0d %0d\n",
                        recf / 2 - 1, keys, btnu, btnd, btnl, btnr, btnc, sw, led, dut.u_game.state, dut.u_game.room_clear,
                        dut.u_game.score, dut.u_game.floor_n, dut.u_game.room_idx, dut.u_game.flash_t,
                        (dut.u_audio.len != 0), dut.u_game.two_p, dut.u_game.php[0], dut.u_game.php[1], dut.menu_on);
            end
            if (recording) recf = recf + 1;
            rt = recf / 2;
            rec_draw = recording && (recf % every == 0);
            dut.u_sync.sim_draw = rec_draw;
            fp = 0;
        end
    end

    task wait_frames(input integer n);
        integer target;
        begin target = frame + n; while (frame < target) @(posedge clk); end
    endtask

    `include "bot.vh"

    // ---------------- helpers ----------------
    wire [1:0] st = dut.u_game.state;
    reg p1_kb = 1, p2_on = 0;           // P1 plays on the keyboard; P2 bot on the arrows
    reg [15:0] extra = 0;               // extra keys held this frame (E, SHIFT, ESC ...)
    reg bot_on = 1, bot_fire = 1;
    integer i, T, t0;

    // P2: stay near P1 and shoot; go to P1 when P1 is down
    task bot2_step(output [15:0] k2);
        integer tx, ty, x, y;
        begin
            x = dut.u_game.px[1]; y = dut.u_game.py[1];
            tx = dut.u_game.px[0] + ((bot_t % 200) < 100 ? 56 : -56); ty = dut.u_game.py[0] + 8;
            if (!dut.u_game.palive[0]) begin tx = dut.u_game.px[0] + 24; ty = dut.u_game.py[0]; end
            if (tx < 40) tx = 40; if (tx > 580) tx = 580;
            k2 = 0;
            k2[11] = (tx > x + 3); k2[10] = (tx < x - 3);
            k2[9]  = (ty > y + 3); k2[8]  = (ty < y - 3);
            k2[12] = !dut.u_game.room_clear;
        end
    endtask

    // one game frame: bots -> keyboard / buttons, then wait
    task step;
        reg [15:0] k1, k2;
        begin
            @(negedge clk);
            if (bot_on && st == 1 && !dut.menu_on) begin
                bot_step;
                if (!bot_fire) btnc = 0;
            end else begin btnu = 0; btnd = 0; btnl = 0; btnr = 0; btnc = 0; end
            k1 = 0;
            // keyboard only while recording: unrecorded frames are short, and the
            // PS/2 bytes would then lag behind the bot by several frames
            if (p1_kb && recording) begin
                k1[0] = btnu; k1[2] = btnd; k1[1] = btnl; k1[3] = btnr; k1[4] = btnc;
                btnu = 0; btnd = 0; btnl = 0; btnr = 0; btnc = 0;
            end
            k2 = 0;
            if (p2_on && bot_on && st == 1 && !dut.menu_on && dut.u_game.palive[1]) bot2_step(k2);
            kb_set(k1 | k2 | extra);
            wait_frames(1);
        end
    endtask

    // All writes into the design happen here, in a clocked block: writes from the
    // scene process (a coroutine) would make Verilator evaluate much of the design
    // twice per clock. The scene process asks with do_act(code, a, b).
    integer act = 0, aa = 0, ab = 0, j, nal;
    reg fast_mode = 1, keybg = 0;
    always @(posedge clk) begin
        dut.u_sync.sim_fast = fast_mode;
        dut.u_render.sim_keybg = keybg;
        case (act)
            1: begin                                                    // heal player aa
                if (dut.u_game.palive[aa] && dut.u_game.php[aa] < 3) dut.u_game.php[aa] <= 3'd6;
                if (dut.u_game.pen[aa] < 120) dut.u_game.pen[aa] <= 8'd200;
            end
            2: begin                                                    // keep the fight going: top up to aa enemies
                nal = 0;
                for (j = 0; j < 8; j = j + 1) if (dut.u_game.ealive[j]) nal = nal + 1;
                if (dut.u_game.spawn_left == 0 && nal < 3) begin
                    dut.u_game.spawn_left <= aa; dut.u_game.spawn_tries <= 0;
                    if (dut.u_game.room_clear) begin dut.u_game.room_clear <= 0; dut.u_game.door_state <= 8'h00; end
                end
            end
            3: begin                                                    // weapon aa in hand
                dut.u_game.pw0[0] <= aa; dut.u_game.pl0[0] <= 0; dut.u_game.pslot[0] <= 0;
                dut.u_game.banner_kind <= 4'd5; dut.u_game.banner_arg <= aa; dut.u_game.banner_t <= 8'd90;
            end
            4: begin                                                    // no enemies left
                dut.u_game.spawn_left <= 0; dut.u_game.waves_left <= 0;
                for (j = 0; j < 8; j = j + 1) dut.u_game.ealive[j] <= 0;
                for (j = 0; j < 32; j = j + 1) dut.u_game.kalv[j] <= 0;
            end
            5: begin dut.u_game.door_dest <= 8'hFF; dut.u_game.room_idx <= 3'd3; end   // exits lead to the boss
            6: begin dut.u_game.pw1[0] <= aa; dut.u_game.pl1[0] <= 0; end              // 2nd hand
            7: begin                                                    // last wave: finish quickly
                dut.u_game.waves_left <= 0; dut.u_game.spawn_left <= 0;
                for (j = 0; j < 8; j = j + 1) if (dut.u_game.ealive[j]) dut.u_game.ehp[j] <= 1;
            end
            8: dut.u_game.pend_chest <= 1;
            9: dut.u_game.pen[0] <= 8'd200;
            10: if (dut.u_game.exp_p0 < aa) dut.u_game.exp_p0 <= aa;
            11: begin                                                   // rooms montage: switch picture
                for (j = 0; j < 8; j = j + 1) dut.u_game.ialv[j] <= 0;
                dut.u_game.room_pic_r <= aa; dut.u_game.px[0] <= 288; dut.u_game.py[0] <= ab;
                dut.u_game.banner_t <= 0;
            end
            12: begin                                                   // a fresh wave of aa, doors shut
                dut.u_game.room_clear <= 0; dut.u_game.spawn_left <= aa; dut.u_game.spawn_tries <= 0;
                dut.u_game.door_state <= 8'h00;
            end
            13: begin                                                   // P2 falls
                dut.u_game.psh[1] <= 0; dut.u_game.php[1] <= 0; dut.u_game.palive[1] <= 0; dut.u_game.shake_t <= 5;
            end
            14: if (dut.u_game.bhp > aa) dut.u_game.bhp <= aa;
            15: begin dut.u_game.php[0] <= 1; dut.u_game.psh[0] <= 0; dut.u_game.pinv[0] <= 0; end
            16: begin dut.u_game.php[0] <= 0; dut.u_game.palive[0] <= 0; end
            17: if (dut.u_game.exp_p0 > aa) dut.u_game.exp_p0 <= aa;          // no level-up yet
            18: begin dut.u_game.px[0] <= 304; dut.u_game.py[0] <= 444; end  // in the front doorway
            19: begin                                                   // sprites: two heroes standing, set weapons
                dut.u_game.px[0] <= 160; dut.u_game.py[0] <= 300; dut.u_game.px[1] <= 420; dut.u_game.py[1] <= 300;
                dut.u_game.pw0[0] <= 3'd4; dut.u_game.pslot[0] <= 0; dut.u_game.pl0[0] <= 0;
                dut.u_game.pw0[1] <= 3'd1; dut.u_game.pslot[1] <= 0; dut.u_game.pl0[1] <= 0;
                dut.u_game.pdir[0] <= 4'd0; dut.u_game.pleft[0] <= 0; dut.u_game.pdir[1] <= 4'd8; dut.u_game.pleft[1] <= 1;
                dut.u_game.exp_p0 <= 0; dut.u_game.exp_p1 <= 0; dut.u_game.banner_t <= 0;
                dut.u_game.pinv[0] <= 0; dut.u_game.pinv[1] <= 0;
            end
            20: begin                                                   // sprites: boss aa standing at (ab, 150), idle
                dut.u_game.balive <= 1; dut.u_game.boss_k <= aa; dut.u_game.bx_b <= ab; dut.u_game.by_b <= 10'd150;
                dut.u_game.bintro <= 7'd100; dut.u_game.bhp <= 8'd200; dut.u_game.bmax <= 8'd200; dut.u_game.bflash <= 0;
                dut.u_game.banner_t <= 0;
                for (j = 0; j < 32; j = j + 1) dut.u_game.kalv[j] <= 0;
            end
            21: begin dut.u_game.bhp <= 8'd60; dut.u_game.bintro <= 7'd100; end      // Hydra below half HP
            default: ;
        endcase
        act = 0;
    end
    task do_act(input integer c, input integer a1, input integer a2);
        begin
            @(negedge clk); act = c; aa = a1; ab = a2;
            @(posedge clk); #1;
        end
    endtask

    integer exp_cap = 20;             // keep the hero at LV1 unless a scene wants a level-up
    task heal(input integer p);       begin do_act(1, p, 0); if (exp_cap < 255) cap_exp(exp_cap); end endtask
    task resummon(input integer n);   begin do_act(2, n, 0); end endtask
    task give_weapon(input integer w);begin do_act(3, w, 0); end endtask
    task end_room;                    begin do_act(4, 0, 0); end endtask
    task cap_exp(input integer e);    begin do_act(17, e, 0); end endtask

    task press(input integer k, input integer n);   // tap a key for n frames
        begin extra[k] = 1; repeat (n) step; extra[k] = 0; end
    endtask

    task start_game;
        begin
            press(4, 3);
            while (st != 1) step;
        end
    endtask

    // walk the bot out of a cleared room into a boss room
    task to_boss;
        begin
            end_room;
            repeat (3) step;
            while (!dut.u_game.room_clear) step;
            do_act(5, 0, 0);
            // unrecorded: skip the walk (furniture in some rooms) and step out of the front door
            bot_on = 0;
            do_act(18, 0, 0);
            extra[2] = 1;
            while (dut.u_game.room_type != 3) begin heal(0); step; end
            extra[2] = 0;
            bot_on = 1;
        end
    endtask

    string scene;
    integer pics [0:6];
    integer k, seg;
    initial begin
        if (!$value$plusargs("scene=%s", scene)) scene = "main";
        outdir = {"sim/demo/", scene};
        nohex = $test$plusargs("nohex");                        // +nohex: only the logs (e.g. a sound re-run)
        lfd = $fopen({outdir, nohex ? "/log2.txt" : "/log.txt"}, "w");
        efd = $fopen({outdir, "/sound.txt"}, "w");
        dbg = $test$plusargs("dbg");
        if (!$value$plusargs("every=%d", every)) every = 2;     // e.g. +every=60: a quick preview
        #400 rst_n = 1;
        fast_mode = !$test$plusargs("nofast");
        repeat (3) wait_frames(1);

        // =====================================================================
        if (scene == "main") begin
            recording = 1;
            while (rt < 1170) begin
                if (rt == 840) sw[0] = 1;
                if (rt == 930) sw[0] = 0;
                if (rt == 990) sw[1] = 0;
                if (rt == 1050) sw[1] = 1;
                step;
            end
            start_game;
            do_act(6, 1, 0);          // a Goose Gun in the 2nd hand
            t0 = 0;
            while (rt < 3000) begin
                T = rt;
                heal(0);
                if (T < 2190) resummon(5);
                if (T >= 2190 && t0 == 0) begin
                    t0 = 1;
                    do_act(7, 0, 0);
                end
                if (t0 == 2 && dut.u_game.banner_kind == 5 && dut.u_game.banner_t > 0) begin
                    t0 = 3; bot_take_any = 0;                        // one new weapon is enough
                end
                if (t0 == 1 && dut.u_game.room_clear) begin
                    t0 = 2; do_act(8, 0, 0); bot_take_any = 1;
                end
                extra = 0;
                if ((T >= 1560 && T < 1564) || (T >= 1800 && T < 1804)) extra[5] = 1;     // E: swap
                if ((T >= 1650 && T < 1654) || (T >= 1950 && T < 1954)) extra[6] = 1;     // SHIFT: dash
                step;
            end
        end

        // =====================================================================
        else if (scene == "weapons") begin
            start_game;
            repeat (100) begin heal(0); step; end
            recording = 1;
            while (rt < 900) begin
                T = rt;
                heal(0); resummon(5);
                do_act(9, 0, 0);
                if (T == 0)   give_weapon(3'd0);
                if (T == 108) give_weapon(3'd1);
                if (T == 216) give_weapon(3'd2);
                if (T == 324) give_weapon(3'd3);
                if (T == 432) give_weapon(3'd4);
                if (T == 540) give_weapon(3'd5);
                exp_cap = (T < 650) ? 20 : (T < 780) ? 90 : 255;
                if (T == 650) do_act(10, 24, 0);
                if (T == 780) do_act(10, 99, 0);
                step;
            end
        end

        // =====================================================================
        else if (scene == "rooms") begin
            pics[0] = 1; pics[1] = 2; pics[2] = 3; pics[3] = 4; pics[4] = 7; pics[5] = 8; pics[6] = 6;
            start_game;
            for (k = 0; k < 7; k = k + 1) begin
                recording = 0;
                repeat (2) step;
                end_room;
                do_act(11, pics[k], (pics[k] == 1) ? 264 : (pics[k] == 2) ? 376 : (pics[k] == 3) ? 384 : 400);
                repeat (2) step;
                do_act(12, 4, 0);
                repeat (50) begin heal(0); step; end
                recording = 1;
                seg = (k + 1) * 600 / 7;
                while (rt < seg) begin heal(0); resummon(4); step; end
            end
        end

        // =====================================================================
        else if (scene == "coop") begin
            sw[0] = 1;
            p2_on = 1;
            start_game;
            repeat (80) begin heal(0); heal(1); step; end
            recording = 1;
            t0 = 0;
            while (rt < 750) begin
                T = rt;
                heal(0); resummon(5);
                if (T < 300) heal(1);
                if (T == 300) begin
                    do_act(13, 0, 0);
                end
                // P1 goes to the fallen partner and stands next to him
                if (!dut.u_game.palive[1]) begin
                    bot_on = 0;
                    extra = 0;
                    extra[3] = (dut.u_game.px[0] + 30 < dut.u_game.px[1]);
                    extra[1] = (dut.u_game.px[0] > dut.u_game.px[1] + 30);
                    extra[2] = (dut.u_game.py[0] + 4 < dut.u_game.py[1]);
                    extra[0] = (dut.u_game.py[0] > dut.u_game.py[1] + 4);
                    extra[4] = 1;
                end else begin
                    bot_on = 1; extra = 0;
                end
                step;
            end
        end

        // =====================================================================
        else if (scene == "boss") begin
            p1_kb = 0;                                                // P1 on the board buttons here
            start_game;
            exp_cap = 255;
            do_act(10, 100, 0);                                       // graduation gown for the bosses
            repeat (200) begin heal(0); step; end
            // ---- floor 1: The Ping
            to_boss;
            recording = 1;
            while (rt < 330) begin heal(0); step; end
            recording = 0;
            do_act(14, 3, 0);
            while (dut.u_game.floor_n == 1) begin heal(0); step; end   // through the portal
            // ---- floor 2: Pelt
            repeat (30) step;
            to_boss;
            recording = 1;
            while (rt < 690) begin heal(0); step; end
            recording = 0;
            do_act(14, 3, 0);
            while (dut.u_game.floor_n == 2) begin heal(0); step; end
            // ---- floor 3: the CPE Hydra, beaten at the end
            repeat (30) step;
            to_boss;
            recording = 1;
            while (rt < 1200) begin
                heal(0);
                if (rt == 1000) do_act(14, 12, 0);
                if (rt > 1000 && !dut.u_game.balive) bot_on = 0;      // stay and watch the portal
                step;
            end
        end

        // =====================================================================
        else if (scene == "pause") begin
            start_game;
            repeat (120) begin heal(0); resummon(4); step; end
            recording = 1;
            while (rt < 450) begin
                T = rt;
                heal(0); if (!dut.menu_on) resummon(4);
                extra = 0;
                if (T >= 60  && T < 63)  extra[7] = 1;      // ESC: open the menu
                if (T >= 120 && T < 123) extra[2] = 1;      // S: down to CONTROLS
                if (T >= 160 && T < 163) extra[4] = 1;      // SPACE: open it
                if (T >= 300 && T < 303) extra[7] = 1;      // ESC: back
                if (T >= 345 && T < 348) extra[0] = 1;      // W: up to RESUME
                if (T >= 380 && T < 383) extra[4] = 1;      // SPACE: resume
                step;
            end
        end

        // =====================================================================
        else if (scene == "over") begin
            start_game;
            for (k = 0; k < 900 && st == 1; k = k + 1) begin heal(0); resummon(4); step; end   // score some points
            recording = 1;
            t0 = 0;
            while (rt < 750) begin
                T = rt;
                extra = 0;
                if (st == 1) begin
                    resummon(4);
                    if (T < 45) heal(0);
                    if (T == 45) do_act(15, 0, 0);
                    if (T > 45) bot_fire = 0;
                    if (T == 150) do_act(16, 0, 0);
                end else bot_fire = 1;
                if (st == 2 && T >= 540 && T < 543) extra[4] = 1;    // SPACE: back to the title
                step;
            end
        end

        else if (scene == "sprites") begin
            // still pictures for cut-outs: heroes at LV1 (P1 Orange Staff, P2 Goose Gun), then each boss
            sw[0] = 1; bot_on = 0;
            start_game;
            end_room;
            repeat (40) step;
            keybg = 1;
            do_act(19, 0, 0); repeat (3) step;
            recording = 1; repeat (8) begin do_act(19, 0, 0); step; end recording = 0;   // rt 0-3: heroes
            for (k = 0; k < 3; k = k + 1) begin
                do_act(20, (k == 0) ? 1 : (k == 1) ? 2 : 0, 260); repeat (4) step;
                recording = 1; repeat (8) begin do_act(20, (k == 0) ? 1 : (k == 1) ? 2 : 0, 260); step; end recording = 0;
            end
            do_act(21, 0, 0); repeat (4) step;                         // the Hydra, angry
            recording = 1; repeat (8) begin do_act(21, 0, 0); step; end recording = 0;
        end

        btnc = 0; btnu = 0; btnd = 0; btnr = 0; btnl = 0;
        kb_set(0);
        if (fd != 0) $fclose(fd);
        $fclose(lfd);
        $fclose(efd);
        $display("%0s: recorded %0d frames, %0d game frames", scene, rt, frame);
        $finish;
    end
endmodule
