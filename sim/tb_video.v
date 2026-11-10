// tb_video: records a gameplay video from the simulation.
//
// A simple "bot" plays 1-player mode with auto-aim: it keeps shooting and
// strafes up and down while enemies are alive, then lines up with the exit
// door and walks through it. Every 2nd frame is written as a PPM image to
// sim/video/ (30 fps); sim/make_video.sh turns them into an MP4.
//
// Pixels are taken from the VGA output pins, matched with the pixel position
// delayed by the same two clocks as the colour pipeline.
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
        .LED(), .LED16_R(), .LED16_G(), .LED16_B(),
        .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(), .AN(),
        .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
        .AUD_PWM(), .AUD_SD(),
        .JA_ATT(), .JA_CMD(), .JA_CLK(), .JA_DAT(1'b1),
        .JB_ATT(), .JB_CMD(), .JB_CLK(), .JB_DAT(1'b1));

    // pixel position delayed to line up with the colour on the pins
    reg [9:0] x1, y1, x2, y2; reg a1, a2;
    always @(posedge clk) begin
        x1 <= dut.vx; y1 <= dut.vy; a1 <= dut.vactive;
        x2 <= x1;     y2 <= y1;     a2 <= a1;
    end

    integer frame = 0, fd = 0, vidx = 0;
    reg recording = 0;
    always @(posedge clk) begin
        if (a2 && x2 == 0 && y2 == 0) begin                 // first pixel of a frame
            frame = frame + 1;
            if (fd != 0) begin $fclose(fd); fd = 0; end
            if (recording && frame[0]) begin
                fd = $fopen($sformatf("sim/video/f%05d.ppm", vidx), "wb");
                $fwrite(fd, "P6\n640 480\n15\n");
                vidx = vidx + 1;
            end
        end
        if (fd != 0 && a2) $fwrite(fd, "%c%c%c", r, g, b);
    end

    task wait_frames(input integer n);
        integer target;
        begin target = frame + n; while (frame < target) @(posedge clk); end
    endtask

    wire [1:0] st    = dut.u_game.state;
    wire [9:0] px    = dut.u_game.px[0];
    wire [9:0] py    = dut.u_game.py[0];
    wire       clear = dut.u_game.room_clear;

    integer f, rooms_done, stuck, last_px, k;
    initial begin
        #400 rst_n = 1;
        recording = 1;
        wait_frames(70);                                   // title screen
        btnc = 1; wait_frames(2); btnc = 0; wait_frames(1);

        rooms_done = 0; f = 0; stuck = 0; last_px = 0;
        while (rooms_done < 3 && st == 1 && f < 2400) begin
            if (!clear) begin
                // fight: shoot (auto-aim) and strafe up and down
                btnc = 1; btnl = 0; btnr = 0;
                btnu = (f % 80) < 40;
                btnd = !btnu;
            end else begin
                // go to the door: walk right; near the door line up with y = 240
                btnc = 0; btnr = 1;
                if (px > 10'd440) begin
                    btnu = (py > 243); btnd = (py < 237);
                end else begin
                    // blocked by a crate: walk diagonally up-right for a while
                    if (px == last_px && stuck == 0) stuck = 40;
                    btnu = (stuck > 0); btnd = 0;
                    if (stuck > 0) stuck = stuck - 1;
                end
            end
            last_px = px;
            wait_frames(1);
            if ($test$plusargs("debug") && dut.u_game.room_bcd == 16'h0002 && (f % 20) == 0)
                for (k = 0; k < 8; k = k + 1)
                    if (dut.u_game.ealive[k])
                        $display("f%0d e%0d t%0d (%0d,%0d) det=%0d dir=%0d  p=(%0d,%0d)", f, k,
                                 dut.u_game.etype[k], dut.u_game.ex[k], dut.u_game.ey[k],
                                 dut.u_game.edet[k], dut.u_game.edir[k], px, py);
            f = f + 1;
            if (dut.u_game.banner == 8'd119) rooms_done = rooms_done + 1;
        end
        // a few seconds of fighting in room 3
        for (f = 0; f < 200 && st == 1; f = f + 1) begin
            btnc = 1; btnr = 0; btnu = (f % 80) < 40; btnd = !btnu;
            wait_frames(1);
        end
        btnc = 0; btnu = 0; btnd = 0; btnr = 0;
        wait_frames(10);
        $display("recorded %0d video frames, game frames %0d, score %h, room %h",
                 vidx, f, dut.u_game.score, dut.u_game.room_bcd);
        $finish;
    end
endmodule
