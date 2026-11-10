// vga_renderer: decides the colour of every pixel while the screen is scanned
// ("racing the beam") -- there is no frame buffer.
//
// Layers, from top to bottom:
//   1. text           (title, game over, HUD, banners)  -> font_rom
//   2. enemy bullets  (8 x 8x8)
//   3. player bullets (16 x 8x8)
//   4. players        (2 x 16x16 sprites drawn 2x = 32x32) -> sprite_rom
//   5. enemies        (8 x 16x16 sprites drawn 2x = 32x32) -> sprite_rom
//   6. room tiles     (floor / wall / crate / door)     -> room_map
//
// The colour is computed from (x, y) combinationally and registered once,
// so the output is one pixel late; top.v delays HSYNC/VSYNC by one clock to match.
module vga_renderer (
    input  wire         clk,
    input  wire [9:0]   x,
    input  wire [9:0]   y,
    input  wire         active,

    input  wire [1:0]   state,
    input  wire         two_p,
    input  wire [2:0]   room_tpl,
    input  wire         door_open,
    input  wire         room_clear,
    input  wire [7:0]   banner,
    input  wire [15:0]  score,
    input  wire [15:0]  hiscore,
    input  wire [15:0]  room_bcd,
    input  wire [7:0]   frame_cnt,
    input  wire         paused,
    input  wire         auto_aim,

    input  wire [19:0]  p_x_flat, p_y_flat,
    input  wire [1:0]   p_alive_flat,
    input  wire [5:0]   p_hp_flat,
    input  wire [1:0]   p_left_flat,
    input  wire [1:0]   p_blink_flat,
    input  wire [79:0]  e_x_flat, e_y_flat,
    input  wire [7:0]   e_alive_flat,
    input  wire [15:0]  e_type_flat,
    input  wire [7:0]   e_flash_flat,
    input  wire [159:0] b_x_flat, b_y_flat,
    input  wire [15:0]  b_alive_flat,
    input  wire [15:0]  b_own_flat,
    input  wire [79:0]  k_x_flat, k_y_flat,
    input  wire [7:0]   k_alive_flat,

    output reg  [11:0]  rgb          // {R[3:0], G[3:0], B[3:0]}
);
    localparam ST_TITLE = 2'd0, ST_PLAY = 2'd1, ST_OVER = 2'd2;

    // ---------------- colour palette ----------------
    localparam [11:0] C_BLACK   = 12'h000, C_WHITE  = 12'hEEF, C_GOLD   = 12'hFC3,
                      C_FLOOR_A = 12'h223, C_FLOOR_B = 12'h233, C_HUD   = 12'h112,
                      C_WALL    = 12'h557, C_WALL_HI = 12'h779, C_MORTAR = 12'h224,
                      C_CRATE   = 12'h964, C_CRATE_D = 12'h531, C_CRATE_L = 12'hB86,
                      C_DOOR    = 12'hB22, C_DOOR_D  = 12'h611, C_DOOR_OPEN = 12'h363,
                      C_P1      = 12'h39F, C_P2      = 12'hF84, C_SKIN  = 12'hFDB, C_DARK = 12'h112,
                      C_SLIME   = 12'h3C5, C_EYE     = 12'hA5E, C_BRUTE = 12'hE44,
                      C_B1      = 12'h8EF, C_B2      = 12'hFE6, C_EBUL  = 12'hF3A,
                      C_HEART   = 12'hE34, C_HEART_E = 12'h545, C_GREY  = 12'h99A;

    integer i;

    // =====================================================================
    // 6. room tiles
    // =====================================================================
    wire [3:0] lx = x[3:0], ly = y[3:0];
    wire [2:0] kind;
    room_map rmap (.tpl(room_tpl), .door_open(door_open), .tx(x[9:4]), .ty(y[8:4]),
                   .kind(kind), .solid());

    reg [11:0] tile_c;
    always @* begin
        case (kind)
            3'd0: tile_c = (x[4] ^ y[4]) ? C_FLOOR_B : C_FLOOR_A;            // floor checker
            3'd1: begin                                                      // brick wall
                if (ly == 4'd0 || ly == 4'd8 ||
                    (lx == 4'd0 && !ly[3]) || (lx == 4'd8 && ly[3]))  tile_c = C_MORTAR;
                else if (ly == 4'd1 || ly == 4'd9)                     tile_c = C_WALL_HI;
                else                                                   tile_c = C_WALL;
            end
            3'd2: begin                                                      // wooden crate
                if (lx == 0 || lx == 15 || ly == 0 || ly == 15)        tile_c = C_CRATE_D;
                else if (lx == ly || lx == 4'd15 - ly)                 tile_c = C_CRATE_D;
                else if (lx == 1 || ly == 1)                           tile_c = C_CRATE_L;
                else                                                   tile_c = C_CRATE;
            end
            3'd3: tile_c = (lx[1:0] == 2'd0 || ly == 0 || ly == 15) ? C_DOOR_D : C_DOOR; // locked
            3'd4: tile_c = (lx[2:0] == ly[2:0]) ? C_FLOOR_B + 12'h020 : C_DOOR_OPEN;     // open
            default: tile_c = C_BLACK;
        endcase
    end

    // =====================================================================
    // 4/5. sprites (players and enemies)
    // =====================================================================
    // players: is (x,y) inside player p's 32x32 box?
    reg        pl_hit;  reg pl_sel;
    reg [3:0]  pl_row, pl_col;
    reg [9:0]  dxp, dyp;
    always @* begin
        pl_hit = 1'b0; pl_sel = 1'b0; pl_row = 0; pl_col = 0;
        for (i = 1; i >= 0; i = i - 1) begin
            dxp = x - p_x_flat[10*i +: 10];
            dyp = y - p_y_flat[10*i +: 10];
            if (p_alive_flat[i] && !p_blink_flat[i] && dxp < 32 && dyp < 32) begin
                pl_hit = 1'b1; pl_sel = i[0];
                pl_row = dyp[4:1];                                          // 2x scale
                pl_col = p_left_flat[i] ? 4'd15 - dxp[4:1] : dxp[4:1];     // mirror when facing left
            end
        end
    end
    wire [1:0] pl_px;
    sprite_rom spr_p (.id(2'd0), .row(pl_row), .col(pl_col), .px(pl_px));

    // enemies: first enemy whose box contains (x,y)
    reg        en_hit; reg [2:0] en_sel;
    reg [3:0]  en_row, en_col;
    reg [9:0]  dxe, dye;
    always @* begin
        en_hit = 1'b0; en_sel = 0; en_row = 0; en_col = 0;
        for (i = 7; i >= 0; i = i - 1) begin
            dxe = x - e_x_flat[10*i +: 10];
            dye = y - e_y_flat[10*i +: 10];
            if (e_alive_flat[i] && dxe < 32 && dye < 32) begin
                en_hit = 1'b1; en_sel = i[2:0];
                en_row = dye[4:1];
                en_col = dxe[4:1];
            end
        end
    end
    wire [1:0] en_type = e_type_flat[2*en_sel +: 2];
    wire [1:0] en_px;
    sprite_rom spr_e (.id(en_type + 2'd1), .row(en_row), .col(en_col), .px(en_px));

    // =====================================================================
    // 2/3. bullets (8x8 with the corners cut off)
    // =====================================================================
    reg        pb_hit, pb_own, kb_hit;
    reg [9:0]  dxb, dyb;
    always @* begin
        pb_hit = 1'b0; pb_own = 1'b0; kb_hit = 1'b0;
        for (i = 0; i < 16; i = i + 1) begin
            dxb = x - b_x_flat[10*i +: 10];
            dyb = y - b_y_flat[10*i +: 10];
            if (b_alive_flat[i] && dxb < 8 && dyb < 8 &&
                !((dxb == 0 || dxb == 7) && (dyb == 0 || dyb == 7))) begin
                pb_hit = 1'b1; pb_own = b_own_flat[i];
            end
        end
        for (i = 0; i < 8; i = i + 1) begin
            dxb = x - k_x_flat[10*i +: 10];
            dyb = y - k_y_flat[10*i +: 10];
            if (k_alive_flat[i] && dxb < 8 && dyb < 8 &&
                !((dxb == 0 || dxb == 7) && (dyb == 0 || dyb == 7)))
                kb_hit = 1'b1;
        end
    end

    // =====================================================================
    // 1. text
    // =====================================================================
    // Small text: 8x8 font scaled x2 -> 16x16 cells, grid starts at y = 8
    // Big text  : 8x8 font scaled x4 -> 32x32 cells
    wire [9:0] ys      = y - 10'd8;
    wire [5:0] s_col   = x[9:4];
    wire [4:0] s_row   = ys[8:4];
    wire [4:0] b_col   = x[9:5];
    wire [3:0] b_row   = y[8:5];

    // pick character n (0 = leftmost) from a string literal of length len
    function [7:0] sch(input [8*24-1:0] s, input [5:0] len, input [5:0] n);
        sch = s[8*(len - 1 - n) +: 8];
    endfunction
    function [7:0] digit(input [3:0] d);
        digit = 8'h30 + {4'b0, d};
    endfunction
    // heart n of a player with hp hearts: full (01) or empty (02)
    function [7:0] heart(input [2:0] hp, input [5:0] n);
        heart = (n < {3'b0, hp}) ? 8'h01 : 8'h02;
    endfunction

    reg [7:0]  s_ch;   reg [11:0] s_color;   // small text character and colour
    reg [7:0]  b_ch;   reg [11:0] b_color;   // big text character and colour
    wire [2:0] hp0 = p_hp_flat[2:0], hp1 = p_hp_flat[5:3];

    always @* begin
        s_ch = 8'h00; s_color = C_WHITE;
        b_ch = 8'h00; b_color = C_GOLD;
        case (state)
        ST_TITLE: begin
            if (b_row == 4'd3 && b_col >= 3 && b_col < 17)
                b_ch = sch("SILICON KNIGHT", 14, b_col - 3);
            if (s_row == 5'd14 && s_col >= 12 && s_col < 29) begin
                s_ch = sch("A DUNGEON SHOOTER", 17, s_col - 12); s_color = C_GREY; end
            if (s_row == 5'd16 && s_col >= 10 && s_col < 29 && frame_cnt[5]) begin
                s_ch = sch("PRESS BTNC TO START", 19, s_col - 10); s_color = C_WHITE; end
            if (s_row == 5'd19 && s_col >= 9 && s_col < 31) begin
                s_ch = sch("SW0 OFF: 1P  BUTTONS  ", 22, s_col - 9); s_color = C_P1; end
            if (s_row == 5'd20 && s_col >= 9 && s_col < 31) begin
                s_ch = sch("SW0 ON : 2P  GAMEPADS ", 22, s_col - 9); s_color = C_P2; end
            if (s_row == 5'd22 && s_col >= 9 && s_col < 31) begin
                s_ch = sch("SW1    : AUTO-AIM     ", 22, s_col - 9); s_color = C_GREY; end
            if (s_row == 5'd26 && s_col >= 13 && s_col < 22) begin
                s_ch = sch("HI-SCORE ", 9, s_col - 13); s_color = C_GREY; end
            if (s_row == 5'd26 && s_col >= 22 && s_col < 26) begin
                s_ch = digit(hiscore[4*(25 - s_col) +: 4]); s_color = C_GOLD; end
        end
        default: begin
            // ---------------- HUD (row 0) ----------------
            if (s_row == 5'd0) begin
                if (s_col == 1 || s_col == 2) begin
                    s_ch = sch("P1", 2, s_col - 1); s_color = C_P1; end
                if (s_col >= 3 && s_col < 9) begin
                    s_ch = heart(hp0, s_col - 3); s_color = (s_ch == 8'h01) ? C_HEART : C_HEART_E; end
                if (two_p && (s_col == 10 || s_col == 11)) begin
                    s_ch = sch("P2", 2, s_col - 10); s_color = C_P2; end
                if (two_p && s_col >= 12 && s_col < 18) begin
                    s_ch = heart(hp1, s_col - 12); s_color = (s_ch == 8'h01) ? C_HEART : C_HEART_E; end
                if (auto_aim && s_col >= 19 && s_col < 22) begin
                    s_ch = sch("AIM", 3, s_col - 19); s_color = C_GREY; end
                if (s_col >= 23 && s_col < 28) s_ch = sch("SCORE", 5, s_col - 23);
                if (s_col >= 29 && s_col < 33) begin
                    s_ch = digit(score[4*(32 - s_col) +: 4]); s_color = C_GOLD; end
                if (s_col >= 34 && s_col < 38) s_ch = sch("ROOM", 4, s_col - 34);
                if (s_col >= 38 && s_col < 40) begin
                    s_ch = digit(room_bcd[4*(39 - s_col) +: 4]); s_color = C_GOLD; end
            end
            // ---------------- banners ----------------
            if (state == ST_PLAY) begin
                if (banner != 0 && s_row == 5'd8 && s_col >= 16 && s_col < 23) begin
                    s_ch = (s_col < 21) ? sch("ROOM ", 5, s_col - 16) : digit(room_bcd[4*(22 - s_col) +: 4]);
                    s_color = C_GOLD; end
                if (room_clear && s_row == 5'd3 && s_col >= 11 && s_col < 29 && frame_cnt[4]) begin
                    s_ch = sch("ROOM CLEAR!  GO >>", 18, s_col - 11); s_color = C_GOLD; end
                if (paused && b_row == 4'd6 && b_col >= 7 && b_col < 13)
                    b_ch = sch("PAUSED", 6, b_col - 7);
            end
            // ---------------- game over panel ----------------
            if (state == ST_OVER) begin
                if (b_row == 4'd4 && b_col >= 5 && b_col < 15)
                    b_ch = sch("GAME OVER!", 10, b_col - 5);
                if (s_row == 5'd14 && s_col >= 15 && s_col < 21) s_ch = sch("SCORE ", 6, s_col - 15);
                if (s_row == 5'd14 && s_col >= 21 && s_col < 25) begin
                    s_ch = digit(score[4*(24 - s_col) +: 4]); s_color = C_GOLD; end
                if (s_row == 5'd16 && s_col >= 12 && s_col < 21) s_ch = sch("HI-SCORE ", 9, s_col - 12);
                if (s_row == 5'd16 && s_col >= 21 && s_col < 25) begin
                    s_ch = digit(hiscore[4*(24 - s_col) +: 4]); s_color = C_GOLD; end
                if (s_row == 5'd18 && s_col >= 15 && s_col < 21) s_ch = sch("ROOMS ", 6, s_col - 15);
                if (s_row == 5'd18 && s_col >= 21 && s_col < 25) begin
                    s_ch = digit(room_bcd[4*(24 - s_col) +: 4]); s_color = C_GOLD; end
                if (s_row == 5'd21 && s_col >= 10 && s_col < 30 && frame_cnt[5]) begin
                    s_ch = sch("PRESS BTNC FOR TITLE", 20, s_col - 10); s_color = C_GREY; end
            end
        end
        endcase
    end

    wire [7:0] s_bits, b_bits;
    font_rom font_s (.ch(s_ch), .row(ys[3:1]),  .bits(s_bits));
    font_rom font_b (.ch(b_ch), .row(y[4:2]),   .bits(b_bits));
    wire s_on = (y >= 10'd8) && (s_ch != 8'h00) && s_bits[3'd7 - x[3:1]];
    wire b_on = (b_ch != 8'h00) && b_bits[3'd7 - x[4:2]];
    // title decoration: a knight and a slime drawn at 2x scale
    wire [1:0] dec_px, dec2_px;
    sprite_rom spr_d1 (.id(2'd0), .row(y[4:1] - 4'd8), .col(x[4:1]),         .px(dec_px));
    sprite_rom spr_d2 (.id(2'd1), .row(y[4:1] - 4'd8), .col(x[4:1] - 4'd8),  .px(dec2_px));

    // =====================================================================
    // Compose the final colour
    // =====================================================================
    reg [11:0] c, game_c;
    always @* begin
        // ----- game world -----
        game_c = tile_c;
        if (en_hit && en_px != 2'd0) begin
            case (en_px)
                2'd1: game_c = e_flash_flat[en_sel] ? C_WHITE :
                               (en_type == 2'd0) ? C_SLIME : (en_type == 2'd1) ? C_EYE : C_BRUTE;
                2'd2: game_c = C_DARK;
                default: game_c = C_WHITE;
            endcase
        end
        if (pl_hit && pl_px != 2'd0) begin
            case (pl_px)
                2'd1: game_c = pl_sel ? C_P2 : C_P1;
                2'd2: game_c = C_DARK;
                default: game_c = C_SKIN;
            endcase
        end
        if (pb_hit) game_c = pb_own ? C_B2 : C_B1;
        if (kb_hit) game_c = C_EBUL;
        if (y < 10'd32) game_c = (y == 10'd31) ? 12'h446 : C_HUD;     // HUD strip

        // ----- per screen -----
        case (state)
            ST_TITLE: begin
                // dark background with a faint tile pattern and a gold frame
                c = (x[4] ^ y[4]) ? 12'h112 : 12'h001;
                if (y >= 64 && y < 68 && x >= 64 && x < 576)   c = C_GOLD;
                if (y >= 156 && y < 160 && x >= 64 && x < 576) c = C_GOLD;
                // a knight and a slime decorate the title
                if (x >= 288 && x < 320 && y >= 176 && y < 208 && dec_px != 2'd0)
                    c = (dec_px == 2'd1) ? C_P1 : (dec_px == 2'd2) ? C_DARK : C_SKIN;
                if (x >= 336 && x < 368 && y >= 176 && y < 208 && dec2_px != 2'd0)
                    c = (dec2_px == 2'd1) ? C_SLIME : (dec2_px == 2'd2) ? C_DARK : C_WHITE;
            end
            ST_OVER: begin
                c = {1'b0, game_c[11:9], 1'b0, game_c[7:5], 1'b0, game_c[3:1]};   // dimmed world
                if (y >= 112 && y < 368 && x >= 128 && x < 512)
                    c = (y < 116 || y >= 364 || x < 132 || x >= 508) ? C_GOLD : 12'h102;
            end
            default: c = paused ? {1'b0, game_c[11:9], 1'b0, game_c[7:5], 1'b0, game_c[3:1]} : game_c;
        endcase

        if (s_on) c = s_color;
        if (b_on) c = b_color;
        if (!active) c = C_BLACK;
    end

    always @(posedge clk) rgb <= c;
endmodule
