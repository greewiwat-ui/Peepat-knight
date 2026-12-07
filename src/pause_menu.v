// pause_menu: ESC during play opens a menu over the frozen game.
//   RESUME     back to the game (ESC does the same)
//   CONTROLS   a page with each player's keys (FIRE or ESC goes back)
//   MAIN MENU  leave the run and go back to the title screen
// Up / down (W S, arrow keys or BTNU BTND) move the cursor, FIRE (any fire key,
// ENTER or BTNC) chooses. Keys are read once a frame and act on the press only.
module pause_menu (
    input  wire       clk,
    input  wire       rst,
    input  wire       frame_tick,
    input  wire       playing,      // game state is PLAY
    input  wire       esc,
    input  wire       up, down, ok,
    output reg        on,           // menu open (the game is paused)
    output reg  [1:0] sel,          // 0 resume, 1 controls, 2 main menu
    output reg        page,         // 0 the menu, 1 the controls page
    output reg        quit          // held until the game has left PLAY
);
    reg esc_q, up_q, down_q, ok_q;
    wire esc_e = esc & ~esc_q, up_e = up & ~up_q, down_e = down & ~down_q, ok_e = ok & ~ok_q;
    always @(posedge clk) begin
        if (rst) begin
            on <= 0; sel <= 0; page <= 0; quit <= 0;
            esc_q <= 1; up_q <= 1; down_q <= 1; ok_q <= 1;
        end else if (frame_tick) begin
            esc_q <= esc; up_q <= up; down_q <= down; ok_q <= ok;
            if (!playing) begin
                on <= 0; sel <= 0; page <= 0; quit <= 0;
            end else if (!on) begin
                if (esc_e) begin on <= 1; sel <= 0; page <= 0; end
            end else if (page) begin
                if (esc_e || ok_e) page <= 0;
            end else begin
                if (esc_e)       on <= 0;
                else if (ok_e) begin
                    case (sel)
                        2'd0:    on <= 0;
                        2'd1:    page <= 1;
                        default: begin quit <= 1; on <= 0; end
                    endcase
                end
                else if (up_e)   sel <= (sel == 2'd0) ? 2'd2 : sel - 2'd1;
                else if (down_e) sel <= (sel == 2'd2) ? 2'd0 : sel + 2'd1;
            end
        end
    end
endmodule
