// tb_ps2_keyboard: checks the keyboard receiver and the 2-player key map.
`timescale 1ns/1ps
module tb_ps2_keyboard;
    reg clk = 0, rst = 1;
    always #20 clk = ~clk;                      // 25 MHz
    `include "kbd.vh"

    wire [6:0] p1, p2;                          // {swap, dash, fire, right, left, down, up}
    wire       seen;
    ps2_keyboard #(.TIMEOUT_CYCLES(2000)) dut (
        .clk(clk), .rst(rst), .ps2_clk(ps2c), .ps2_data(ps2d),
        .p1_cmd(p1), .p2_cmd(p2), .seen(seen));

    integer fails = 0;
    task check(input ok, input [80*8:1] msg);
        begin
            if (ok) $display("PASS: %0s", msg);
            else begin $display("FAIL: %0s (p1=%b p2=%b)", msg, p1, p2); fails = fails + 1; end
        end
    endtask

    integer i;
    initial begin
        #200 rst = 0; #200;
        check(p1 == 0 && p2 == 0 && !seen, "nothing pressed after reset");

        // ---- player 1 ----
        kb_press(0, 8'h1D);  check(p1 == 7'b0000001, "W = P1 up");
        kb_press(0, 8'h23);  check(p1 == 7'b0001001, "W + D = P1 up-right (two keys held)");
        check(seen, "keyboard detected");
        kb_release(0, 8'h1D); check(p1 == 7'b0001000, "W released, D still held");
        kb_release(0, 8'h23);
        kb_press(0, 8'h1C);  check(p1 == 7'b0000100, "A = P1 left");   kb_release(0, 8'h1C);
        kb_press(0, 8'h1B);  check(p1 == 7'b0000010, "S = P1 down");   kb_release(0, 8'h1B);
        kb_press(0, 8'h29);  check(p1 == 7'b0010000, "SPACE = P1 fire"); kb_release(0, 8'h29);
        kb_press(0, 8'h5A);  check(p1 == 7'b0000000, "ENTER does nothing"); kb_release(0, 8'h5A);
        kb_press(0, 8'h24);  check(p1 == 7'b1000000, "E = P1 swap");   kb_release(0, 8'h24);
        kb_press(0, 8'h12);  check(p1 == 7'b0100000, "LEFT SHIFT = P1 dash"); kb_release(0, 8'h12);
        check(p1 == 0 && p2 == 0, "P1 keys never touched P2");

        // ---- player 2: arrows ----
        kb_press(1, 8'h75);  check(p2 == 7'b0000001, "UP arrow = P2 up");       kb_release(1, 8'h75);
        kb_press(1, 8'h6B);  check(p2 == 7'b0000100, "LEFT arrow = P2 left");   kb_release(1, 8'h6B);
        kb_press(1, 8'h74);  check(p2 == 7'b0001000, "RIGHT arrow = P2 right"); kb_release(1, 8'h74);
        // Down arrow (E0 72) and Numpad 2 (72) share a code: only E0 tells them apart
        kb_press(1, 8'h72);  check(p2 == 7'b0000010, "DOWN arrow = P2 down, not swap");
        kb_press(0, 8'h72);  check(p2 == 7'b1000010, "NUMPAD 2 = P2 swap while DOWN held");
        kb_release(1, 8'h72); check(p2 == 7'b1000000, "DOWN released, NUMPAD 2 still held");
        kb_release(0, 8'h72); check(p2 == 0, "NUMPAD 2 released");

        // ---- player 2: numpad set and no-numpad set ----
        kb_press(0, 8'h69);  check(p2 == 7'b0010000, "NUMPAD 1 = P2 fire"); kb_release(0, 8'h69);
        kb_press(0, 8'h7A);  check(p2 == 7'b0100000, "NUMPAD 3 = P2 dash"); kb_release(0, 8'h7A);
        kb_press(0, 8'h4A);  check(p2 == 7'b0010000, "/ = P2 fire (no numpad)"); kb_release(0, 8'h4A);
        kb_press(0, 8'h49);  check(p2 == 7'b1000000, ". = P2 swap (no numpad)"); kb_release(0, 8'h49);
        kb_press(0, 8'h59);  check(p2 == 7'b0100000, "RIGHT SHIFT = P2 dash (no numpad)"); kb_release(0, 8'h59);
        check(p1 == 0 && p2 == 0, "all released");

        // ---- both players at once: 6 keys held ----
        kb_press(0, 8'h1D); kb_press(0, 8'h23); kb_press(0, 8'h29);
        kb_press(1, 8'h72); kb_press(1, 8'h6B); kb_press(0, 8'h4A);
        check(p1 == 7'b0011001 && p2 == 7'b0010110, "both players move diagonally and fire");
        kb_release(0, 8'h1D); kb_release(0, 8'h23); kb_release(0, 8'h29);
        kb_release(1, 8'h72); kb_release(1, 8'h6B); kb_release(0, 8'h4A);

        // ---- robustness ----
        kb_press(1, 8'h12); kb_press(1, 8'h75);          // "fake shift" before an arrow
        check(p1 == 0 && p2 == 7'b0000001, "E0 12 fake shift is not P1 dash");
        kb_release(1, 8'h75); kb_release(1, 8'h12);
        kb_press(0, 8'h1C); kb_byte(8'h1C); kb_byte(8'h1C);   // typematic repeat
        check(p1 == 7'b0000100, "key repeat keeps the key held");
        kb_release(0, 8'h1C);
        kb_press(0, 8'h3A);  check(p1 == 0 && p2 == 0, "unused key (M) ignored"); kb_release(0, 8'h3A);

        // a frame with wrong parity is dropped
        begin : bad_parity
            reg [10:0] f;
            f = {1'b1, (^8'h1D), 8'h1D, 1'b0};           // even parity = wrong
            for (i = 0; i < 11; i = i + 1) begin ps2d = f[i]; #KB_HALF ps2c = 0; #KB_HALF ps2c = 1; end
            ps2d = 1; #(KB_HALF*4);
        end
        check(p1 == 0, "frame with bad parity is ignored");

        // a frame cut off half way is dropped after the timeout, the next one is fine
        ps2d = 0;
        for (i = 0; i < 5; i = i + 1) begin #KB_HALF ps2c = 0; #KB_HALF ps2c = 1; end
        ps2d = 1; #200_000;
        kb_press(0, 8'h1D);  check(p1 == 7'b0000001, "recovers after a broken frame");
        kb_release(0, 8'h1D);

        if (fails == 0) $display("ALL KEYBOARD CHECKS PASSED");
        else            $display("%0d KEYBOARD CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
