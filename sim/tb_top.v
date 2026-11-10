// tb_top: whole-system simulation of Silicon Knight.
//
// Plays a short scripted game (1-player, auto-aim on) and writes the raw VGA
// signals of selected frames to sim/out/frame_NNN.txt. sim/vga_to_png.py
// rebuilds the picture from HSYNC/VSYNC timing, which also checks that the
// sync pulses and the colour data are lined up correctly.
//
// Self-checks print PASS / FAIL lines:
//   - the game leaves the title screen when BTNC is pressed
//   - the first room gets cleared and its door opens
//   - walking through the door loads room 2
//   - the score goes up
//   +twoplayer : a 2-player game starts with both knights
//   +gameover  : standing still gets the knight killed -> game over -> title
//
// Run (from the project root):
//   iverilog -g2005 -DSIM -o sim/tb_top.vvp sim/tb_top.v src/*.v && vvp sim/tb_top.vvp
`timescale 1ns/1ps
module tb_top;
    reg clk = 0;
    always #20 clk = ~clk;            // 25 MHz (clk_gen passes it straight through in SIM)

    reg        rst_n = 0;
    reg        btnc = 0, btnu = 0, btnd = 0, btnl = 0, btnr = 0;
    reg [15:0] sw = 16'h0000;

    wire [3:0] r, g, b;
    wire       hs, vs;

    top #(.DEBOUNCE_CYCLES(4), .PS2_POLL_CYCLES(400_000)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(rst_n),
        .BTNC(btnc), .BTNU(btnu), .BTND(btnd), .BTNL(btnl), .BTNR(btnr), .SW(sw),
        .LED(), .LED16_R(), .LED16_G(), .LED16_B(),
        .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(), .AN(),
        .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
        .AUD_PWM(), .AUD_SD(),
        .JA_ATT(), .JA_CMD(), .JA_CLK(), .JA_DAT(1'b1),   // no pads connected
        .JB_ATT(), .JB_CMD(), .JB_CLK(), .JB_DAT(1'b1)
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
        begin
            capture_frame = f;
        end
    endtask
    // a capture starts at one VSYNC falling edge and ends at the next
    always @(posedge clk) begin
        if (vs_prev && !vs) begin
            if (fd != 0) begin $fclose(fd); fd = 0; end
            if (frame == capture_frame) begin
                fd = $fopen($sformatf("sim/out/frame_%03d.txt", frame), "w");
            end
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

    // shorthand for the game state
    wire [1:0]  st    = dut.u_game.state;
    wire [15:0] score = dut.u_game.score;
    wire [15:0] room  = dut.u_game.room_bcd;

    integer t;
    initial begin
        $display("Silicon Knight system simulation");
        sw[1] = 1;                           // auto-aim on
        if ($test$plusargs("twoplayer")) begin
            // ---------- 2-player smoke test (no pads attached) ----------
            sw[0] = 1;
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0;
            wait_frames(2);
            check(st == 1 && dut.u_game.two_p,         "2-player game starts");
            check(dut.u_game.palive[1] == 1,           "player 2 is in the game");
            capture(frame + 30);
            wait_frames(32);
            if (fails == 0) $display("ALL CHECKS PASSED");
            else            $display("%0d CHECK(S) FAILED", fails);
            $finish;
        end
        if ($test$plusargs("gameover")) begin
            // ---------- losing test: stand still, never shoot ----------
            sw[1] = 0;
            #400 rst_n = 1;
            wait_frames(3);
            btnc = 1; wait_frames(2); btnc = 0;
            t = 0;
            while (st == 1 && t < 3000) begin wait_frames(1); t = t + 1; end
            check(st == 2,                       "player loses all HP -> game over");
            check(dut.u_game.php[0] == 0,        "player 1 HP is 0");
            $display("      game over after %0d frames", t);
            capture(frame + 2);
            wait_frames(4);
            btnc = 1; wait_frames(2); btnc = 0; wait_frames(2);
            check(st == 0,                       "BTNC returns to the title screen");
            if (fails == 0) $display("ALL CHECKS PASSED");
            else            $display("%0d CHECK(S) FAILED", fails);
            $finish;
        end
        #400 rst_n = 1;

        // ---------- title screen ----------
        capture(2);
        wait_frames(3);
        check(st == 0, "starts on the title screen");

        // ---------- press start ----------
        btnc = 1; wait_frames(2); btnc = 0;
        wait_frames(1);
        check(st == 1, "BTNC starts the game");
        capture(frame + 2);
        wait_frames(3);

        // ---------- fight in room 1: stand still and shoot (auto-aim) ----------
        btnc = 1;
        capture(frame + 20);
        t = 0;
        while (!dut.u_game.room_clear && t < 900) begin wait_frames(1); t = t + 1; end
        check(dut.u_game.room_clear, "room 1 cleared");
        check(dut.u_game.door_open,  "exit door opens");
        check(score != 16'h0000,     "score increased");
        $display("      room 1 cleared after %0d frames, score %h", t, score);
        btnc = 0;
        capture(frame + 3);
        wait_frames(5);

        // ---------- walk right through the door ----------
        btnr = 1;
        t = 0;
        while (room == 16'h0001 && t < 400) begin wait_frames(1); t = t + 1; end
        btnr = 0;
        check(room == 16'h0002, "walking through the door loads room 2");
        capture(frame + 2);
        wait_frames(4);

        // ---------- room 2: fight a bit ----------
        btnc = 1;
        capture(frame + 40);
        wait_frames(42);
        btnc = 0;

        $display("score %h, room %h, P1 HP %0d", score, room, dut.u_game.php[0]);
        if (fails == 0) $display("ALL CHECKS PASSED");
        else            $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
