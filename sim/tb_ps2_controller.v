// tb_ps2_controller: checks the PS2 gamepad reader against a model of a pad.
//
// The pad model shifts its answer out on DAT (LSB first, changing on the
// falling edge of CLK while ATT is low) and records the command bytes it
// receives on CMD (sampled on the rising edge).
//
// Run: iverilog -g2005 -o sim/tb_ps2.vvp sim/tb_ps2_controller.v src/ps2_controller.v && vvp sim/tb_ps2.vvp
`timescale 1ns/1ps
module tb_ps2_controller;
    reg clk = 0;
    always #20 clk = ~clk;
    reg rst = 1;

    wire att, cmd, sclk;
    reg  dat = 1;
    wire [6:0] ctrl;
    wire start, connected;

    ps2_controller #(.HALF_BIT(4), .GAP_CYCLES(10), .POLL_CYCLES(200)) dut (
        .clk(clk), .rst(rst), .att(att), .cmd(cmd), .sclk(sclk), .dat(dat),
        .ctrl(ctrl), .start(start), .connected(connected));

    // ---------------- pad model ----------------
    reg [7:0] resp [0:8];
    reg [7:0] got  [0:8];
    reg       pad_present = 1;
    integer   byte_i = 0, bit_i = 0;

    always @(negedge att) begin byte_i = 0; bit_i = 0; end
    always @(negedge sclk) if (!att) dat <= pad_present ? resp[byte_i][bit_i] : 1'b1;
    always @(posedge sclk) if (!att) begin
        got[byte_i][bit_i] = cmd;
        if (bit_i == 7) begin bit_i = 0; byte_i = byte_i + 1; end
        else bit_i = bit_i + 1;
    end

    integer fails = 0;
    task check(input cond, input [8*48-1:0] msg);
        begin
            if (cond) $display("PASS  %0s", msg);
            else begin $display("FAIL  %0s", msg); fails = fails + 1; end
        end
    endtask

    task wait_poll;   // wait for one complete transaction
        begin
            @(negedge att); @(posedge att); repeat (5) @(posedge clk);
        end
    endtask

    initial begin
        // digital pad: UP and CROSS pressed (0 = pressed)
        resp[0] = 8'hFF; resp[1] = 8'h41; resp[2] = 8'h5A;
        resp[3] = 8'b1110_1111;   // bit4 UP
        resp[4] = 8'b1011_1111;   // bit6 CROSS
        resp[5] = 8'hFF; resp[6] = 8'hFF; resp[7] = 8'hFF; resp[8] = 8'hFF;
        repeat (4) @(posedge clk); rst = 0;

        wait_poll;
        check(got[0] == 8'h01 && got[1] == 8'h42, "sends 01 42 poll command");
        check(connected,                         "pad detected (0x5A)");
        check(ctrl == 7'b0010001,                 "UP + CROSS -> up + fire");
        check(!start,                            "START not pressed");

        // LEFT + CIRCLE (dash) + START
        resp[3] = 8'b0111_0111;   // bit7 LEFT, bit3 START
        resp[4] = 8'b1101_1111;   // bit5 CIRCLE
        wait_poll; wait_poll;
        check(ctrl == 7'b0100100,                 "LEFT + CIRCLE -> left + dash");
        check(start,                             "START pressed");

        // TRIANGLE swaps the weapon
        resp[3] = 8'hFF; resp[4] = 8'b1110_1111;   // bit4 TRIANGLE
        wait_poll; wait_poll;
        check(ctrl == 7'b1000000,                "TRIANGLE -> swap weapon");

        // analog mode: left stick pushed right
        resp[1] = 8'h73; resp[3] = 8'hFF; resp[4] = 8'hFF;
        resp[7] = 8'hFF;          // LX = full right
        resp[8] = 8'h80;          // LY = centre
        wait_poll; wait_poll;
        check(ctrl == 7'b0001000,                 "analog stick right -> right");

        // pad unplugged: DAT stays high (pull-up)
        pad_present = 0;
        wait_poll; wait_poll;
        check(!connected && ctrl == 0,           "no pad -> not connected, no input");

        if (fails == 0) $display("ALL CHECKS PASSED");
        else            $display("%0d CHECK(S) FAILED", fails);
        $finish;
    end
endmodule
