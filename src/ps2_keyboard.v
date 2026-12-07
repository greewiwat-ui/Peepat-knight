// ps2_keyboard: reads a keyboard and turns it into the two players' commands.
//
// A USB keyboard plugged into the Nexys A7 "USB HOST" port is presented to the
// FPGA as a PS/2 keyboard on PS2_CLK / PS2_DATA (the board's PIC24 does the USB
// part). The keyboard drives both lines:
//   - 11-bit frames: start(0), 8 data bits LSB first, odd parity, stop(1)
//   - data is valid on the falling edge of PS2_CLK (10-16 kHz)
//
// Scan code set 2:
//   key pressed  : <code>            or  E0 <code>      (extended keys)
//   key released : F0 <code>         or  E0 F0 <code>
// The E0 prefix matters: Down arrow is E0 72 but Numpad 2 is plain 72.
//
// Player 1 : W A S D move, SPACE fire, E swap weapon, LEFT SHIFT dash
//            (or the board: BTNU/D/L/R move, BTNC fire, SW14 swap, SW15 dash)
// Player 2 : arrow keys move, then either set works at the same time
//              numpad      : 1 fire, 2 swap weapon, 3 dash
//              no numpad   : / fire, . swap weapon, RIGHT SHIFT dash
// ESC (either player) opens / closes the pause menu.
// Command bit order: {swap, dash, fire, right, left, down, up}
module ps2_keyboard #(
    parameter integer TIMEOUT_CYCLES = 50_000   // 2 ms without a clock edge: drop a half-received frame
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       ps2_clk,
    input  wire       ps2_data,
    output wire [6:0] p1_cmd,
    output wire [6:0] p2_cmd,
    output reg        esc,          // ESC held
    output reg        seen          // a valid frame has been received (keyboard present)
);
    // ---------------- synchronise and filter the two lines ----------------
    reg [7:0] cfilt;
    reg [1:0] dsync;
    reg       cstable, cprev;
    always @(posedge clk) begin
        cfilt <= {cfilt[6:0], ps2_clk};
        dsync <= {dsync[0], ps2_data};
        if      (cfilt == 8'hFF) cstable <= 1'b1;
        else if (cfilt == 8'h00) cstable <= 1'b0;
        cprev <= cstable;
    end
    wire fall = cprev & ~cstable;

    // ---------------- receive one 11-bit frame ----------------
    reg [3:0]  nbits;
    reg [10:0] shreg;
    reg [15:0] idle;
    reg        byte_ok;
    reg [7:0]  byte_in;
    always @(posedge clk) begin
        byte_ok <= 1'b0;
        if (rst) begin
            nbits <= 0; idle <= 0;
        end else if (fall) begin
            idle  <= 0;
            shreg <= {dsync[1], shreg[10:1]};
            if (nbits == 4'd10) begin
                nbits <= 0;
                // shreg[10:1] now holds start + 8 data + parity; dsync[1] is the stop bit
                if (!shreg[1] && dsync[1] && (^shreg[10:2])) begin
                    byte_in <= shreg[9:2];
                    byte_ok <= 1'b1;
                end
            end else nbits <= nbits + 1'b1;
        end else if (nbits != 0) begin
            if (idle >= TIMEOUT_CYCLES) begin nbits <= 0; idle <= 0; end
            else idle <= idle + 1'b1;
        end
    end

    // ---------------- decode scan codes into held keys ----------------
    reg is_ext, is_break;
    reg k_w, k_a, k_s, k_d, k_e, k_space, k_enter, k_lshift;
    reg k_up, k_down, k_left, k_right;
    reg k_kp1, k_kp2, k_kp3, k_slash, k_dot, k_rshift;

    always @(posedge clk) begin
        if (rst) begin
            is_ext <= 0; is_break <= 0; seen <= 0; esc <= 0;
            {k_w, k_a, k_s, k_d, k_e, k_space, k_enter, k_lshift} <= 8'b0;
            {k_up, k_down, k_left, k_right} <= 4'b0;
            {k_kp1, k_kp2, k_kp3, k_slash, k_dot, k_rshift} <= 6'b0;
        end else if (byte_ok) begin
            seen <= 1'b1;
            if      (byte_in == 8'hE0) is_ext   <= 1'b1;
            else if (byte_in == 8'hF0) is_break <= 1'b1;
            else begin
                if (!is_ext) begin
                    case (byte_in)
                        8'h1D: k_w      <= ~is_break;
                        8'h1C: k_a      <= ~is_break;
                        8'h1B: k_s      <= ~is_break;
                        8'h23: k_d      <= ~is_break;
                        8'h24: k_e      <= ~is_break;
                        8'h29: k_space  <= ~is_break;
                        8'h5A: k_enter  <= ~is_break;
                        8'h12: k_lshift <= ~is_break;
                        8'h59: k_rshift <= ~is_break;
                        8'h69: k_kp1    <= ~is_break;
                        8'h72: k_kp2    <= ~is_break;
                        8'h7A: k_kp3    <= ~is_break;
                        8'h4A: k_slash  <= ~is_break;
                        8'h49: k_dot    <= ~is_break;
                        8'h76: esc      <= ~is_break;
                        default: ;
                    endcase
                end else begin
                    // extended keys. E0 12 / E0 59 ("fake shifts" some keyboards
                    // send around the arrow keys) fall in the default and are ignored.
                    case (byte_in)
                        8'h75: k_up    <= ~is_break;
                        8'h72: k_down  <= ~is_break;
                        8'h6B: k_left  <= ~is_break;
                        8'h74: k_right <= ~is_break;
                        default: ;
                    endcase
                end
                is_ext   <= 1'b0;
                is_break <= 1'b0;
            end
        end
    end

    assign p1_cmd = {k_e, k_lshift, k_space, k_d, k_a, k_s, k_w};   // ENTER is not used
    assign p2_cmd = {k_kp2 | k_dot, k_kp3 | k_rshift, k_kp1 | k_slash,
                     k_right, k_left, k_down, k_up};
endmodule
