// input_mux: merges the board buttons and the keyboard into the two players'
// command signals, so the game core never knows which one is in use.
//   Player 1 : keyboard (WASD ...) OR the board buttons -- both always work.
//              BTNU/BTND/BTNL/BTNR move, BTNC fires, flipping SW14 swaps weapon,
//              flipping SW15 dashes.
//   Player 2 : keyboard only (arrow keys ...). Used when SW0 = 1 (2-player).
// Command bit order: {swap, dash, fire, right, left, down, up}
module input_mux (
    input  wire       clk,
    input  wire       sw_swap,      // SW14 (synchronised)
    input  wire       sw_dash,      // SW15 (synchronised)
    input  wire       btn_u, btn_d, btn_l, btn_r, btn_c,
    input  wire [6:0] kb_p1, kb_p2,
    output wire [6:0] p1_cmd,
    output wire [6:0] p2_cmd,
    output wire       start          // start / confirm on the title & game-over screens
);
    // flipping SW14 / SW15 (either way) becomes a 40 ms "swap" / "dash" press so the
    // 60 Hz game sees it
    reg        sw_last, sd_last;
    reg [19:0] swap_cnt, dash_cnt;
    always @(posedge clk) begin
        sw_last <= sw_swap;
        sd_last <= sw_dash;
        if (sw_swap != sw_last)  swap_cnt <= 20'd1_000_000;
        else if (swap_cnt != 0)  swap_cnt <= swap_cnt - 1'b1;
        if (sw_dash != sd_last)  dash_cnt <= 20'd1_000_000;
        else if (dash_cnt != 0)  dash_cnt <= dash_cnt - 1'b1;
    end
    wire board_swap = (swap_cnt != 0);
    wire board_dash = (dash_cnt != 0);

    wire [6:0] board_cmd = {board_swap, board_dash, btn_c, btn_r, btn_l, btn_d, btn_u};

    assign p1_cmd = board_cmd | kb_p1;
    assign p2_cmd = kb_p2;
    // any fire key (or BTNC) starts the game
    assign start  = btn_c | kb_p1[4] | kb_p2[4];
endmodule
