// tb_video: records a gameplay video from the simulation.
//
// The bot from sim/bot.vh plays 1-player mode with auto-aim: rooms 1-1 and
// 1-2, then the boss of floor 1 and into floor 2. Demo shortcuts (test only,
// not part of the game): after room 1-2 the exits are set to lead to the boss
// (skipping rooms 1-3 and 1-4 to keep the video short), and the knight is
// healed when low so the bot does not die before the boss. Every 2nd frame is written as a PPM image
// to sim/video/ (30 fps); sim/make_video.sh turns them into MP4 and GIF.
//
// +forms : a transformation demo instead (weapons dropped on the knight in room 1-1).
//
// Pixels are taken from the VGA output pins, matched with the pixel position
// delayed by the same three clocks as the colour pipeline.
`timescale 1ns/1ps
module tb_video;
    reg clk = 0;
    always #20 clk = ~clk;

    reg        rst_n = 0;
    reg        btnc = 0, btnu = 0, btnd = 0, btnl = 0, btnr = 0;
    reg [15:0] sw = 16'h0002;            // SW1 = auto-aim

    wire [3:0] r, g, b;
    wire       hs, vs;

    top #(.DEBOUNCE_CYCLES(4)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(rst_n),
        .BTNC(btnc), .BTNU(btnu), .BTND(btnd), .BTNL(btnl), .BTNR(btnr), .SW(sw),
        .LED(), .LED16_R(), .LED16_G(), .LED16_B(), .LED17_R(), .LED17_G(), .LED17_B(),
        .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(), .AN(),
        .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
        .AUD_PWM(), .AUD_SD(),
        .JA_ATT(), .JA_CMD(), .JA_CLK(), .JA_DAT(1'b1),
        .JB_ATT(), .JB_CMD(), .JB_CLK(), .JB_DAT(1'b1));

    // pixel position delayed to line up with the colour on the pins
    reg [9:0] x1, y1, x2, y2, x3, y3; reg a1, a2, a3;
    always @(posedge clk) begin
        x1 <= dut.vx; y1 <= dut.vy; a1 <= dut.vactive;
        x2 <= x1;     y2 <= y1;     a2 <= a1;
        x3 <= x2;     y3 <= y2;     a3 <= a2;
    end

    integer frame = 0, fd = 0, vidx = 0;
    reg recording = 0;
    always @(posedge clk) begin
        if (a3 && x3 == 0 && y3 == 0) begin                 // first pixel of a frame
            frame = frame + 1;
            if (fd != 0) begin $fclose(fd); fd = 0; end
            if (recording && frame[0]) begin
                fd = $fopen($sformatf("sim/video/f%05d.ppm", vidx), "wb");
                $fwrite(fd, "P6\n640 480\n15\n");
                vidx = vidx + 1;
            end
        end
        if (fd != 0 && a3) $fwrite(fd, "%c%c%c", r, g, b);
    end

    task wait_frames(input integer n);
        integer target;
        begin target = frame + n; while (frame < target) @(posedge clk); end
    endtask

    `include "bot.vh"

    wire [1:0] st = dut.u_game.state;
    integer f, last_room, last_floor;
    initial begin
        #400 rst_n = 1;
        recording = 1;
        wait_frames(70);                                   // title screen
        btnc = 1; wait_frames(2); btnc = 0; wait_frames(1);
        last_room = 1; last_floor = 1;
        if ($test$plusargs("forms")) begin
            // ---- transformation demo: weapons are dropped on the knight (like a chest drop)
            //      while the bot fights in room 1-1: gun path, then staff path ----
            for (f = 0; f < 700 && st == 1; f = f + 1) begin
                @(negedge clk);
                if (dut.u_game.php[0] < 3) dut.u_game.php[0] = 3'd6;
                if (f == 60 || f == 160 || f == 240 || f == 360 || f == 460 || f == 540) begin
                    dut.u_game.ix[7] = dut.u_game.px[0]; dut.u_game.iy[7] = dut.u_game.py[0];
                    dut.u_game.itype[7] = 3'd4; dut.u_game.ilock[7] = 0; dut.u_game.ialv[7] = 1;
                    dut.u_game.idata[7] = (f < 300) ? 5'd1 : 5'd5;        // shotgun x3, then nova staff x3
                end
                if (f == 370) dut.u_game.ialv[7] = 0;                     // tidy away the dropped shotgun
                if (dut.u_game.room_clear && dut.u_game.spawn_left == 0 && f < 620) begin
                    // keep the fight going for the demo: summon another wave
                    dut.u_game.room_clear = 0; dut.u_game.spawn_left = 4'd5; dut.u_game.spawn_tries = 0;
                    dut.u_game.door_state = 8'h00;
                end
                bot_step;
                wait_frames(1);
                if (f % 100 == 0) $display("frame %0d form %0d", f, dut.u_game.pform[0]);
            end
            btnc = 0; btnu = 0; btnd = 0; btnr = 0; btnl = 0;
            wait_frames(10);
            $display("recorded %0d video frames", vidx);
            $finish;
        end
        for (f = 0; f < 3600 && st == 1 && !(dut.u_game.floor_n == 2 && dut.u_game.room_clear); f = f + 1) begin
            @(negedge clk);
            if (dut.u_game.php[0] < 3) dut.u_game.php[0] = 3'd6;   // demo: keep the knight alive
            if (dut.u_game.floor_n == 1 && dut.u_game.room_idx == 2 && dut.u_game.room_clear) begin
                dut.u_game.room_idx = 3'd4; dut.u_game.door_dest = 8'hFF;   // demo: skip to the boss
            end
            bot_step;
            wait_frames(1);
            if (dut.u_game.room_idx != last_room || dut.u_game.floor_n != last_floor) begin
                $display("frame %0d: entered %0d-%0d (type %0d), score %h, weapons %0d/%0d lv %0d/%0d",
                         f, dut.u_game.floor_n, dut.u_game.room_idx, dut.u_game.room_type, dut.u_game.score,
                         dut.u_game.pw0[0], dut.u_game.pw1[0], dut.u_game.pl0[0], dut.u_game.pl1[0]);
                last_room = dut.u_game.room_idx; last_floor = dut.u_game.floor_n;
            end
        end
        btnc = 0; btnu = 0; btnd = 0; btnr = 0; btnl = 0;
        wait_frames(40);
        $display("recorded %0d video frames, %0d game frames, score %h, floor %0d room %0d",
                 vidx, f, dut.u_game.score, dut.u_game.floor_n, dut.u_game.room_idx);
        $finish;
    end
endmodule
