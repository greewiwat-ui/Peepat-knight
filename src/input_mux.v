// input_mux: merges the board buttons and the keyboard into the two players'
// command signals, so the game core never knows which one is in use.
//   Player 1 : keyboard (WASD ...) OR the board buttons -- both always work.
//              BTNU/BTND/BTNL/BTNR move, BTNC fires, flipping SW15 swaps weapon.
//   Player 2 : keyboard only (arrow keys ...). Used when SW0 = 1 (2-player).
// Command bit order: {swap, dash, fire, right, left, down, up}
module input_mux (
    input  wire       clk,
    input  wire       sw_swap,      // SW15 (synchronised)
    input  wire       btn_u, btn_d, btn_l, btn_r, btn_c,
    input  wire [6:0] kb_p1, kb_p2,
    output wire [6:0] p1_cmd,
    output wire [6:0] p2_cmd,
    output wire       start          // start / confirm on the title & game-over screens
);
    // a change of SW15 becomes a 40 ms "swap" press so the 60 Hz game sees it
    reg        sw_last;
    reg [19:0] swap_cnt;
    always @(posedge clk) begin
        sw_last <= sw_swap;
        if (sw_swap != sw_last)  swap_cnt <= 20'd1_000_000;
        else if (swap_cnt != 0)  swap_cnt <= swap_cnt - 1'b1;
    end
    wire board_swap = (swap_cnt != 0);

    wire [6:0] board_cmd = {board_swap, 1'b0, btn_c, btn_r, btn_l, btn_d, btn_u};

    assign p1_cmd = board_cmd | kb_p1;
    assign p2_cmd = kb_p2;
    // any fire key (or BTNC) starts the game
    assign start  = btn_c | kb_p1[4] | kb_p2[4];
endmodule
