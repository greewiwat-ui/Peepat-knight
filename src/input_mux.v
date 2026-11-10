// input_mux: turns either the board buttons or the two gamepads into the same
// player-command signals, so the game core never knows which is in use.
//   SW0 = 0 : 1-player, Player 1 on BTNU/BTND/BTNL/BTNR, BTNC = fire,
//             flipping SW2 (either way) swaps the weapon
//   SW0 = 1 : 2-player, Player 1 on pad A (Pmod JA), Player 2 on pad B (Pmod JB)
// Command bit order: {swap, dash, fire, right, left, down, up}
module input_mux (
    input  wire       clk,
    input  wire       two_player,   // SW0
    input  wire       sw_swap,      // SW2 (synchronised)
    input  wire       btn_u, btn_d, btn_l, btn_r, btn_c,
    input  wire [6:0] pad_a, pad_b,
    input  wire       pad_a_start, pad_b_start,
    output wire [6:0] p1_cmd,
    output wire [6:0] p2_cmd,
    output wire       start          // start / confirm on the title & game-over screens
);
    // a change of SW2 becomes a 40 ms "swap" press so the 60 Hz game sees it
    reg        sw_last;
    reg [19:0] swap_cnt;
    always @(posedge clk) begin
        sw_last <= sw_swap;
        if (sw_swap != sw_last)  swap_cnt <= 20'd1_000_000;
        else if (swap_cnt != 0)  swap_cnt <= swap_cnt - 1'b1;
    end
    wire board_swap = (swap_cnt != 0);

    wire [6:0] board_cmd = {board_swap, 1'b0, btn_c, btn_r, btn_l, btn_d, btn_u};

    assign p1_cmd = two_player ? pad_a : board_cmd;
    assign p2_cmd = two_player ? pad_b : 7'b0;
    // BTNC always works as START so the game can be started without a pad.
    assign start  = btn_c | (two_player & (pad_a_start | pad_b_start | pad_a[4] | pad_b[4]));
endmodule
