// input_mux: turns either the board buttons or the two gamepads into the same
// player-command signals, so the game core never knows which is in use.
//   SW0 = 0 : 1-player, Player 1 on BTNU/BTND/BTNL/BTNR, BTNC = fire
//   SW0 = 1 : 2-player, Player 1 on pad A (Pmod JA), Player 2 on pad B (Pmod JB)
// Command bit order: {dash, fire, right, left, down, up}
module input_mux (
    input  wire       two_player,   // SW0
    input  wire       btn_u, btn_d, btn_l, btn_r, btn_c,
    input  wire [5:0] pad_a, pad_b,
    input  wire       pad_a_start, pad_b_start,
    output wire [5:0] p1_cmd,
    output wire [5:0] p2_cmd,
    output wire       start          // start / confirm on the title & game-over screens
);
    wire [5:0] board_cmd = {1'b0, btn_c, btn_r, btn_l, btn_d, btn_u};

    assign p1_cmd = two_player ? pad_a : board_cmd;
    assign p2_cmd = two_player ? pad_b : 6'b0;
    // BTNC always works as START so the game can be started without a pad.
    assign start  = btn_c | (two_player & (pad_a_start | pad_b_start | pad_a[4] | pad_b[4]));
endmodule
