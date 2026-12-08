// vga_renderer: decides the colour of every pixel while the screen is scanned
// ("racing the beam") -- there is no frame buffer.
//
// Two pipeline stages (so the long paths fit in one 40 ns clock each):
//   Stage A: from (x, y) work out WHAT is at this pixel: the floor/wall tile,
//            shadows, the two front-most characters (depth sorted by their
//            feet), held weapons, items, bullets, particles, effects, HUD and
//            text. Only "which sprite, which row/column" is decided here.
//   Stage B: read the sprite / font ROMs and the palette, then stack the
//            layers (bottom -> top):
//            tile (darkened under shadows) -> item / door icon -> characters
//            -> held weapons -> bullets -> particles & effects -> HUD -> text
//            -> screen flash.
// The output colour is 2 clocks after (x, y); top.v delays the sync pulses.
module vga_renderer (
    input  wire         clk,
    input  wire [9:0]   x,
    input  wire [9:0]   y,
    input  wire         active,

    input  wire [1:0]   state,
    input  wire         two_p,
    input  wire [3:0]   floor_n,
    input  wire [2:0]   room_idx,
    input  wire [1:0]   room_type,
    input  wire [2:0]   room_tpl,
    input  wire [3:0]   room_pic,      // which room picture, 1..8
    input  wire [7:0]   door_state,
    input  wire [7:0]   door_dest,
    input  wire         room_clear,
    input  wire [7:0]   banner_t,
    input  wire [3:0]   banner_kind,
    input  wire [4:0]   banner_arg,
    input  wire [3:0]   flash_t,
    input  wire [3:0]   shake_t,
    input  wire [15:0]  score,
    input  wire [15:0]  hiscore,
    input  wire [7:0]   frame_cnt,
    input  wire         paused,
    input  wire         menu_on,         // ESC pause menu open
    input  wire [1:0]   menu_sel,        // 0 resume, 1 controls, 2 main menu
    input  wire         menu_page,       // 1: the controls page
    input  wire         auto_aim,

    input  wire [19:0]  p_x_flat, p_y_flat,
    input  wire [1:0]   p_alive_flat,
    input  wire [1:0]   p_down_flat,     // fallen, waiting to be revived (drawn grey)
    input  wire [13:0]  p_rev_flat,      // revive progress 0..119 per player
    input  wire [5:0]   p_hp_flat, p_sh_flat,
    input  wire [15:0]  p_en_flat,
    input  wire [7:0]   p_dir_flat,
    input  wire [1:0]   p_left_flat, p_move_flat, p_blink_flat,
    input  wire [5:0]   p_wpn_flat,
    input  wire [3:0]   p_wlv_flat,
    input  wire [5:0]   p_wpn2_flat,
    input  wire [1:0]   p_muz_flat,
    input  wire [5:0]   p_form_flat,     // outfit per hero: 0 student, 1 shop jacket, 2 gown
    input  wire [15:0]  exp_in,          // {P2 EXP, P1 EXP}
    input  wire [1:0]   p_tr_flat,
    input  wire [79:0]  e_x_flat, e_y_flat,
    input  wire [7:0]   e_alive_flat,
    input  wire [31:0]  e_type_flat,     // 4 bits per enemy
    input  wire [15:0]  e_aux_flat,      // 2 bits per enemy: 7-seg digit, transistor ON
    input  wire [7:0]   e_flash_flat, e_summon_flat, e_left_flat,
    input  wire [9:0]   boss_x, boss_y,
    input  wire         boss_alive,
    input  wire [7:0]   boss_hp, boss_maxhp,
    input  wire         boss_flash,
    input  wire [1:0]   boss_kind,       // 0 The CPE Hydra, 1 The Ping, 2 Pelt
    input  wire [239:0] b_x_flat, b_y_flat,
    input  wire [23:0]  b_alive_flat,
    input  wire [71:0]  b_kind_flat,
    input  wire [319:0] k_x_flat, k_y_flat,
    input  wire [31:0]  k_alive_flat, k_big_flat,
    input  wire [95:0]  k_pz_flat,       // 3 bits per enemy bullet: 0 orb, 1 pizza slice, 2 whole pizza, 3 rock, 4 void orb
    input  wire         gw_on,           // Pelt's well (black hole), centre gw_x / gw_y
    input  wire [9:0]   gw_x, gw_y,
    input  wire [3:0]   gc_on, gc_soon,  // gravity-crush marks (centres), about to slam
    input  wire [39:0]  gc_x_flat, gc_y_flat,
    input  wire [159:0] f_x_flat, f_y_flat,
    input  wire [15:0]  f_alive_flat,
    input  wire [31:0]  f_kind_flat,
    input  wire [79:0]  f_life_flat,
    input  wire [63:0]  f_col_flat,
    input  wire [79:0]  i_x_flat, i_y_flat,
    input  wire [7:0]   i_alive_flat,
    input  wire [23:0]  i_type_flat,
    input  wire [39:0]  i_data_flat,

    output reg  [11:0]  rgb
);
    localparam ST_TITLE = 2'd0, ST_PLAY = 2'd1, ST_OVER = 2'd2;
    integer i, j, k, m, n;

    // =====================================================================
    // Small helper functions
    // =====================================================================
    // ---- player bullets: CPE / KMUTT weapons, little pictures, 2 bits a pixel (0 = clear) ----
    //   0 ant (ant gun), 1 goose (goose gun), 2 spark (multimeter), 5 sine wave (oscilloscope): 8x8
    function [1:0] pbul8(input [2:0] k, input [2:0] x, input [2:0] y);
        reg [15:0] r;
        begin
            case ({k, y})
                6'o00: r = 16'h0004;
                6'o01: r = 16'h0011;
                6'o02: r = 16'h2828;
                6'o03: r = 16'hBEAE;
                6'o04: r = 16'hAA2A;
                6'o05: r = 16'h1110;
                6'o06: r = 16'h4041;
                6'o11: r = 16'h00F0;
                6'o12: r = 16'h00F5;
                6'o13: r = 16'h03C0;
                6'o14: r = 16'h3FC0;
                6'o15: r = 16'hFFE0;
                6'o16: r = 16'h2A80;
                6'o20: r = 16'h00C0;
                6'o21: r = 16'h03C0;
                6'o22: r = 16'h0F00;
                6'o23: r = 16'h2FFE;
                6'o24: r = 16'h00F0;
                6'o25: r = 16'h03C0;
                6'o26: r = 16'h0C00;
                6'o51: r = 16'h3C00;
                6'o52: r = 16'hC300;
                6'o53: r = 16'h8383;
                6'o54: r = 16'h00EB;
                6'o55: r = 16'h003C;
                default: r = 16'h0000;
            endcase
            pbul8 = r[5'd15 - {1'b0, x, 1'b0} -: 2];
        end
    endfunction
    //   3 lightning bolt (power supply), 4 giant orange (orange staff): 12x12
    function [1:0] pbul12(input orange, input [3:0] x, input [3:0] y);
        reg [23:0] r;
        begin
            case ({orange, y})
                5'd0: r = 24'h02B000;
                5'd1: r = 24'h0BE000;
                5'd2: r = 24'h2F8000;
                5'd3: r = 24'hBE8000;
                5'd4: r = 24'hBFAA80;
                5'd5: r = 24'hABFFE0;
                5'd6: r = 24'h02FFA0;
                5'd7: r = 24'h02FE00;
                5'd8: r = 24'h0BE000;
                5'd9: r = 24'h2F8000;
                5'd10: r = 24'h2E0000;
                5'd11: r = 24'h200000;
                5'd16: r = 24'h000500;
                5'd17: r = 24'h001400;
                5'd18: r = 24'h02AA80;
                5'd19: r = 24'h0AFEA0;
                5'd20: r = 24'h2BFAA8;
                5'd21: r = 24'h2BEAA8;
                5'd22: r = 24'h2AAAA8;
                5'd23: r = 24'h2AAAA8;
                5'd24: r = 24'h2AAAA8;
                5'd25: r = 24'h0AAAA0;
                5'd26: r = 24'h02AA80;
                default: r = 24'h000000;
            endcase
            pbul12 = (x < 4'd12) ? r[5'd23 - {x, 1'b0} -: 2] : 2'd0;
        end
    endfunction
    // a fallen hero: grey with a cold tint, (r + 2g + b) / 4
    function [11:0] greyc(input [11:0] c);
        reg [5:0] l;
        begin
            l = {2'b0, c[11:8]} + {1'b0, c[7:4], 1'b0} + {2'b0, c[3:0]};
            greyc = {l[5:2], l[5:2], (l[5:2] == 4'hF) ? 4'hF : l[5:2] + 4'd1};
        end
    endfunction
    function [9:0] absd(input [9:0] a, input [9:0] b);
        absd = (a > b) ? a - b : b - a;
    endfunction
    // octagonal distance (close to a circle, no multiplier needed)
    function [9:0] odist(input [9:0] ax, input [9:0] ay);
        reg [10:0] d;
        begin
            d = (ax > ay) ? {1'b0, ax} + {2'b0, ay[9:1]} : {1'b0, ay} + {2'b0, ax[9:1]};
            odist = d[10] ? 10'h3F0 : d[9:0];            // saturate (no wrap-around rings)
        end
    endfunction
    function [11:0] rainbow(input [2:0] h);
        case (h)
            3'd0: rainbow = 12'hF44; 3'd1: rainbow = 12'hF94; 3'd2: rainbow = 12'hFE4; 3'd3: rainbow = 12'h8F4;
            3'd4: rainbow = 12'h4FC; 3'd5: rainbow = 12'h4AF; 3'd6: rainbow = 12'h96F; default: rainbow = 12'hF6D;
        endcase
    endfunction
    function [11:0] fxcol(input [3:0] c, input [2:0] h);
        case (c)
            4'd0: fxcol = 12'hFFF; 4'd1: fxcol = 12'hFD4; 4'd2: fxcol = 12'hF83; 4'd3: fxcol = 12'hF44;
            4'd4: fxcol = 12'h6F6; 4'd5: fxcol = 12'h6EF; 4'd6: fxcol = 12'hC7F; default: fxcol = rainbow(h);
        endcase
    endfunction
    function [11:0] darken(input [11:0] c);            // about 60 %
        darken = {c[11:8] - {2'b0, c[11:10]} - {3'b0, c[11]},
                  c[7:4]  - {2'b0, c[7:6]}   - {3'b0, c[7]},
                  c[3:0]  - {2'b0, c[3:2]}   - {3'b0, c[3]}};
    endfunction
    function [11:0] halfc(input [11:0] c);
        halfc = {1'b0, c[11:9], 1'b0, c[7:5], 1'b0, c[3:1]};
    endfunction
    function [11:0] brighten(input [11:0] c, input [3:0] a);
        brighten = {((c[11:8] + a) < c[11:8]) ? 4'hF : c[11:8] + a,
                    ((c[7:4]  + a) < c[7:4])  ? 4'hF : c[7:4]  + a,
                    ((c[3:0]  + a) < c[3:0])  ? 4'hF : c[3:0]  + a};
    endfunction
    // half width of a shadow ellipse row (rows 0..5)
    function [4:0] shw(input [2:0] r);
        case (r) 3'd0: shw = 7; 3'd1: shw = 10; 3'd2: shw = 12; 3'd3: shw = 12; 3'd4: shw = 10; default: shw = 7; endcase
    endfunction
    // 8x8 round bullet mask
    function bmask8(input [2:0] dx, input [2:0] dy);
        bmask8 = !(((dx == 0 || dx == 7) && (dy <= 1 || dy >= 6)) || ((dx == 1 || dx == 6) && (dy == 0 || dy == 7)));
    endfunction
    // string helpers
    // pizza slice, 8x8: 0 none, 1 crust, 2 cheese, 3 pepperoni (pixel x at bits 2x+1:2x)
    //   oooooooo / oyyryyyo / .oyyyro. / .oryyyo. / ..oyyo.. / ..oyro.. / ...oo... / ........
    function [1:0] slice_px(input [2:0] xx, input [2:0] yy);
        reg [15:0] r;
        begin
            case (yy)
                3'd0: r = 16'b01_01_01_01_01_01_01_01;
                3'd1: r = 16'b01_10_10_10_11_10_10_01;
                3'd2: r = 16'b00_01_11_10_10_10_01_00;
                3'd3: r = 16'b00_01_10_10_10_11_01_00;
                3'd4: r = 16'b00_00_01_10_10_01_00_00;
                3'd5: r = 16'b00_00_01_11_10_01_00_00;
                3'd6: r = 16'b00_00_00_01_01_00_00_00;
                default: r = 16'b0;
            endcase
            slice_px = r[2*xx +: 2];
        end
    endfunction

    // enemy sprite ids (16x16, drawn at 2x) and main colour sets, by enemy type
    //   0 resistor 2-3      1 op-amp 4-5        2 capacitor 6-7     3 LED 8-9 (blinks fast)
    //   4 Nexys A7 41-42    5 NAND gate 57-58   6 D flip-flop 59-60 7 7-segment 61-63 ('3','2','1')
    //   8 MUX 64-65         9 diode 66-67      10 battery 68-69    11 transistor 70 OFF / 71 ON
    function [6:0] enemy_sprite(input [3:0] t, input [1:0] aux, input f);
        case (t)
            4'd0, 4'd1, 4'd2, 4'd3: enemy_sprite = {3'b0, t[1:0], 1'b0} + 7'd2 + {6'b0, f};
            4'd4:    enemy_sprite = 7'd41 + {6'b0, f};
            4'd5:    enemy_sprite = 7'd57 + {6'b0, f};
            4'd6:    enemy_sprite = 7'd59 + {6'b0, f};
            4'd7:    enemy_sprite = 7'd61 + {5'b0, aux};
            4'd8:    enemy_sprite = 7'd64 + {6'b0, f};
            4'd9:    enemy_sprite = 7'd66 + {6'b0, f};
            4'd10:   enemy_sprite = 7'd68 + {6'b0, f};
            default: enemy_sprite = 7'd70 + {6'b0, aux[0]};
        endcase
    endfunction
    function [2:0] enemy_main(input [3:0] t);
        case (t)
            4'd0, 4'd1, 4'd2, 4'd3: enemy_main = {1'b0, t[1:0]} + 3'd2;
            4'd4, 4'd7: enemy_main = 3'd5;     // red PCB / red segments
            4'd5:       enemy_main = 3'd1;     // NAND gate: light blue
            4'd6:       enemy_main = 3'd0;     // D flip-flop: navy chip
            4'd8:       enemy_main = 3'd6;     // MUX: teal
            default:    enemy_main = 3'd7;     // diode, battery, transistor: metal
        endcase
    endfunction

    function [7:0] sch(input [8*32-1:0] s, input [5:0] len, input [5:0] nn);
        sch = s[8*(len - 1 - nn) +: 8];
    endfunction
    function [7:0] digit(input [3:0] d);
        digit = 8'h30 + {4'b0, d};
    endfunction

    // =====================================================================
    // STAGE A
    // =====================================================================
    // ---------------- screen shake ----------------
    wire [2:0] shk = (shake_t == 0) ? 3'd0 : {1'b0, shake_t[3:2]} + 3'd1;
    wire [9:0] wx = (frame_cnt[0] ? x + {7'b0, shk} : x - {7'b0, shk});
    wire [9:0] wy = (y < 10'd32) ? y : (frame_cnt[1] ? y + {7'b0, shk} : y - {7'b0, shk});
    // Look-ahead coordinates: the beam moves one pixel per clock, so the heavy layers
    // (characters, bullets, effects) start working on a pixel one or two clocks early
    // and hand their part-results on through registers (stage P below).
    //   p* = the next pixel (1 clock ahead), q* = the pixel after that (2 clocks ahead)
    wire [9:0] px1 = (x == 10'd799) ? 10'd0 : x + 10'd1;
    wire [9:0] py1 = (x == 10'd799) ? ((y == 10'd524) ? 10'd0 : y + 10'd1) : y;
    wire [9:0] qx1 = (x >= 10'd798) ? x - 10'd798 : x + 10'd2;
    wire [9:0] qy1 = (x >= 10'd798) ? ((y == 10'd524) ? 10'd0 : y + 10'd1) : y;
    wire [9:0] pwx = (frame_cnt[0] ? px1 + {7'b0, shk} : px1 - {7'b0, shk});
    wire [9:0] pwy = (py1 < 10'd32) ? py1 : (frame_cnt[1] ? py1 + {7'b0, shk} : py1 - {7'b0, shk});
    wire [9:0] qwx = (frame_cnt[0] ? qx1 + {7'b0, shk} : qx1 - {7'b0, shk});
    wire [9:0] qwy = (qy1 < 10'd32) ? qy1 : (frame_cnt[1] ? qy1 + {7'b0, shk} : qy1 - {7'b0, shk});

    // ---------------- tiles ----------------
    wire [3:0] lx = wx[3:0], ly = wy[3:0];
    wire [2:0] kind, kind_below;
    room_map rmap  (.pic(room_pic), .tpl(room_tpl), .door_state(door_state), .tx(wx[9:4]), .ty(wy[8:4]),        .sx(wx[3]), .sy(wy[3]), .kind(kind),       .solid());
    room_map rmapb (.pic(room_pic), .tpl(room_tpl), .door_state(door_state), .tx(wx[9:4]), .ty(wy[8:4] + 5'd1), .sx(wx[3]), .sy(wy[3]), .kind(kind_below), .solid());

    // picture room: the background comes from block RAM instead of tiles.
    // bg_q arrives one clock later, together with the stage A -> B registers.
    wire [9:0] bgy = (wy > 10'd479) ? 10'd479 : wy;
    wire [9:0] bgx = (wx > 10'd639) ? 10'd639 : wx;
    wire [4:0]  bg_q;
    wire [11:0] bg_rgb;
`ifdef SIM
    // simulation only (sim/tb_demo.v +scene=sprites): a flat key colour behind the
    // sprites, so they can be cut out as transparent pictures
    reg sim_keybg = 1'b0;
    wire [11:0] bg_rgb_room;
    rooms_palette u_bgpal (.pic(room_pic), .idx(bg_q), .rgb(bg_rgb_room));
    assign bg_rgb = sim_keybg ? 12'h0F0 : bg_rgb_room;
`else
    rooms_palette u_bgpal (.pic(room_pic), .idx(bg_q), .rgb(bg_rgb));
`endif
    bg_rom        u_bg    (.clk(clk), .pic(room_pic), .px(bgx[9:1]), .py(bgy[8:1]), .q(bg_q));
    // door tiles (locked bars / open) are still drawn as tiles on top of the picture
    wire pic_px = (room_pic != 3'd0) && (y >= 10'd32) && (kind != 3'd3) && (kind != 3'd4);

    // colour themes: floor 1 dungeon, 2 ice cave, 3 volcano, 4 forest ruins
    reg [11:0] c_fa, c_fb, c_wall, c_whi, c_mort, c_top;
    always @* begin
        case (floor_n[1:0] - 2'd1)
            2'd0: begin c_fa = 12'h334; c_fb = 12'h233; c_wall = 12'h567; c_whi = 12'h789; c_mort = 12'h223; c_top = 12'h445; end
            2'd1: begin c_fa = 12'h468; c_fb = 12'h357; c_wall = 12'h7AC; c_whi = 12'hBDF; c_mort = 12'h346; c_top = 12'h68A; end
            2'd2: begin c_fa = 12'h532; c_fb = 12'h422; c_wall = 12'h843; c_whi = 12'hB64; c_mort = 12'h311; c_top = 12'h632; end
            default: begin c_fa = 12'h353; c_fb = 12'h243; c_wall = 12'h465; c_whi = 12'h697; c_mort = 12'h132; c_top = 12'h354; end
        endcase
    end

    reg [11:0] tile_c;
    reg        front;
    always @* begin
        front = (kind_below == 3'd0) || (kind_below == 3'd4) || (kind_below == 3'd2);
        case (kind)
            3'd0: begin                                              // stone floor
                tile_c = (wx[5] ^ wy[5]) ? c_fa : c_fb;
                if (lx == 0 || ly == 0) tile_c = darken(tile_c);
                else if (lx == ly && lx[3:2] == 2'b01 && (wx[7:5] ^ wy[7:5]) == 3'b101) tile_c = darken(tile_c);   // a few cracks
            end
            3'd1: begin                                              // wall
                if (front) begin                                     // front face: bricks
                    if (ly[2:0] == 3'd0 || (ly[3] ? lx == 4'd4 : lx == 4'd12)) tile_c = c_mort;
                    else if (ly[2:0] == 3'd1)                                    tile_c = c_whi;
                    else                                                         tile_c = c_wall;
                end else begin                                       // top face
                    tile_c = (lx == 0 || ly == 0) ? c_wall : c_top;
                end
            end
            3'd2: begin                                              // wooden crate (3D)
                if (ly <= 4'd3) tile_c = (lx == 0 || lx == 15 || ly == 0) ? 12'h531 : 12'hC96;  // lid
                else if (lx == 0 || lx == 15 || ly == 15 || ly == 4'd4) tile_c = 12'h421;
                else if (lx == ly || lx == 4'd19 - ly) tile_c = 12'h642;
                else tile_c = 12'h975;
            end
            3'd3: tile_c = ((lx[1:0] == 2'd0) || (ly[2:0] == frame_cnt[3:1])) ? 12'hF66 : 12'h912;   // energy bars
            3'd4: tile_c = (lx == 0 || lx == 15 || ly == 0 || ly == 15) ? 12'h6C8 : c_fb;            // open door
            default: tile_c = 12'h000;
        endcase
    end

    // ---------------- shadows under characters ----------------
    reg shadow;
    reg [9:0] sdx, sdy;
    always @* begin
        shadow = 1'b0;
        for (i = 0; i < 2; i = i + 1) begin
            sdx = absd(wx, p_x_flat[10*i +: 10] + 10'd16);
            sdy = wy - (p_y_flat[10*i +: 10] + 10'd27);
            if (p_alive_flat[i] && sdy < 6 && sdx < {5'b0, shw(sdy[2:0])}) shadow = 1'b1;
        end
        for (i = 0; i < 8; i = i + 1) begin
            sdx = absd(wx, e_x_flat[10*i +: 10] + 10'd16);
            sdy = wy - (e_y_flat[10*i +: 10] + ((e_type_flat[4*i +: 4] == 4'd3) ? 10'd30 : 10'd27));
            if (e_alive_flat[i] && !e_summon_flat[i] && sdy < 6 && sdx < {5'b0, shw(sdy[2:0])}) shadow = 1'b1;
        end
        sdx = absd(wx, boss_x + 10'd32);
        sdy = wy - (boss_y + 10'd54);
        if (boss_alive && sdy < 12 && sdx < {4'b0, shw(sdy[3:1]), 1'b0}) shadow = 1'b1;
    end

    // ---------------- characters, depth sorted ----------------
    // candidate list: 0-1 knights, 2-9 enemies, 10 boss. Keep the two front-most hits.
    reg        c1_hit, c2_hit;
    reg [6:0]  c1_id, c2_id;  reg [3:0] c1_row, c1_col, c2_row, c2_col;
    reg [3:0]  c1_main, c2_main; reg c1_flash, c2_flash; reg c1_grey, c2_grey;
    reg [10:0] c1_key, c2_key;
    reg        h; reg [6:0] hid; reg [3:0] hrow, hcol; reg [3:0] hmain; reg hfl; reg hgr; reg [10:0] hkey;
    reg        hface; reg [3:0] hfs; reg [3:0] hfpx;
    reg        c1_face, c2_face; reg [3:0] c1_fs, c2_fs; reg [3:0] c1_fpx, c2_fpx;
    // each hero's head is a pixelated photo of that player (face_rom): 32x32, drawn from 16 px
    // above the hero's box so the big head sits on the small body (rows 16-31)
    // which face each hero shows: P1 0 at LV1, 6 at LV2, 7 at LV3 (1 while levelling up);
    // P2 2 at LV1, 4 at LV2, 5 at LV3 (3 while levelling up)
    wire [2:0] fsel0 = p_tr_flat[0] ? 3'd1 :
                       (p_form_flat[2:0] == 3'd2) ? 3'd7 : (p_form_flat[2:0] == 3'd1) ? 3'd6 : 3'd0;
    wire [2:0] fsel1 = p_tr_flat[1] ? 3'd3 :
                       (p_form_flat[5:3] == 3'd2) ? 3'd5 : (p_form_flat[5:3] == 3'd1) ? 3'd4 : 3'd2;
    // P2's LV2 / LV3 photos sit 3 px lower so the chin rests on the collar
    // (stage P: these use the next pixel, pwx / pwy)
    wire [9:0] fy0 = pwy - p_y_flat[9:0]   + 10'd16, fx0 = pwx - p_x_flat[9:0];
    wire [9:0] fy1 = pwy - p_y_flat[19:10] + ((fsel1 == 3'd4 || fsel1 == 3'd5) ? 10'd13 : 10'd16), fx1 = pwx - p_x_flat[19:10];
    wire [4:0] fxm0 = p_left_flat[0] ? 5'd31 - fx0[4:0] : fx0[4:0];
    wire [4:0] fxm1 = p_left_flat[1] ? 5'd31 - fx1[4:0] : fx1[4:0];
    wire [3:0] fpx0, fpx1;
    face_rom u_face0 (.face({1'b0, fsel0}), .row(fy0[4:0]), .col(fxm0), .px(fpx0));
    // ---- boss geometry: stage Q, two pixels ahead (qwx / qwy), registered into stage P ----
    // Pelt wears the TA's face (8), angry (9) below half HP
    // TA face at 1.5x (48 x 48 on screen), chin on the collar: row / col = 2/3 of the screen offset
    //   Pelt's chin rests on his collar (49 px above boss_y), The Ping's on his shoulders (26)
    wire [9:0] bfy = qwy - boss_y + ((boss_kind == 2'd2) ? 10'd49 : 10'd26), bfx = qwx - boss_x - 10'd8;
    wire [13:0] bfy_m = bfy[5:0] * 8'd171, bfx_m = bfx[5:0] * 8'd171;   // x*171>>8 == x*2/3 for x < 48
    wire [4:0] bf_row = bfy_m[12:8], bf_col = bfx_m[12:8];
    // TA faces 8 / 9 (Pelt), golem faces 10 / 11; the angry one below half HP
    wire [3:0] bfs = ((boss_kind == 2'd2) ? 4'd8 : 4'd10) + (({boss_hp, 1'b0} < {1'b0, boss_maxhp}) ? 4'd1 : 4'd0);
    // The CPE Hydra: a three-necked dragon (sprite 33-40 drawn at 3x, 96x96, top-left at
    // (boss_x - 16, boss_y - 32)). On the end of each neck sits a photo face at 1.5x (48x48)
    // inside a scaly mane with spikes and two horns (drawn here, colours = face palette 13):
    // The Ping on the left (10 / 11), a new face in the middle (12), Pelt on the right (8 / 9).
    // Head centres from (boss_x, boss_y): left (-20, -31), middle (33, -58), right (86, -31);
    // they follow the body's two frames and each also bobs 0..3 px on its own beat (side
    // heads sway outwards too), twice as fast once the Hydra is angry (below half HP).
    wire hangry = ({boss_hp, 1'b0} < {1'b0, boss_maxhp});
    wire [2:0] hph = hangry ? frame_cnt[5:3] : frame_cnt[6:4];
    function [10:0] tri4(input [2:0] t);                  // 0 1 2 3 3 2 1 0
        tri4 = {9'b0, t[2] ? ~t[1:0] : t[1:0]};
    endfunction
    wire [10:0] hf3 = frame_cnt[4] ? 11'd3 : 11'd0;
    wire [10:0] oc = tri4(hph), ol = tri4(hph + 3'd3), orr = tri4(hph + 3'd5);
    wire [10:0] sl = tri4(hph + 3'd6), sr = tri4(hph + 3'd1);
    wire [10:0] wx1 = {1'b0, qwx} - {1'b0, boss_x}, wy1 = {1'b0, qwy} - {1'b0, boss_y};
    // offsets from each head centre (11-bit two's complement)
    wire [10:0] hdx_c = wx1 - 11'd33,       hdy_c = wy1 + 11'd58 + hf3 - oc;
    wire [10:0] hdx_l = wx1 + 11'd20 + sl,  hdy_l = wy1 + 11'd31 - hf3 - ol;
    wire [10:0] hdx_r = wx1 - 11'd86 - sr,  hdy_r = wy1 + 11'd31 - hf3 - orr;
    function [10:0] mag(input [10:0] v); mag = v[10] ? -v : v; endfunction
    function [21:0] dist2(input [10:0] dx, input [10:0] dy);
        reg [10:0] ax, ay;
        begin ax = mag(dx); ay = mag(dy); dist2 = ax * ax + ay * ay; end
    endfunction
    // mane / spikes / horns around one head: palette-13 index, 0 = nothing
    //   1 outline, 2 dark scales, 3 light scales, 4 orange spike, 5 horn, 6 horn tip
    function [3:0] dframe(input [10:0] dx, input [10:0] dy);
        reg [10:0] ax, ay, r, pp, u, v;
        reg [21:0] d2;
        reg [15:0] t, hc, h90, df, lim;
        begin
            dframe = 4'd0;
            ax = mag(dx); ay = mag(dy);
            if (ax < 11'd48 && ay < 11'd48) begin
                d2 = ax * ax + ay * ay;
                // horns: from just above the mane, curving up and out
                if (dy[10] && ay >= 11'd18 && ay <= 11'd46) begin
                    t   = {5'b0, ay} - 16'd18;                       // 0..28 up the horn
                    hc  = 16'd1080 + 16'd40 * t + t * t;             // centre line x90
                    h90 = 16'd90 * {5'b0, ax};
                    df  = (h90 > hc) ? h90 - hc : hc - h90;
                    lim = 16'd540 - 16'd15 * t;
                    if (df <= lim)
                        dframe = (df > lim - 16'd135 || ay >= 11'd45) ? 4'd1 : (t > 16'd16) ? 4'd6 : 4'd5;
                end
                if (dframe == 4'd0) begin
                    if (d2 <= 22'd900)
                        dframe = (d2 > 22'd784) ? 4'd1 : (d2 > 22'd576) ? 4'd2 : 4'd3;
                    else begin
                        // spikes: up, left, right (axis) and the four diagonals
                        if (ax <= 11'd4 && dy[10]) begin r = ay; pp = ax; end
                        else if (ay <= 11'd4)      begin r = ax; pp = ay; end
                        else                       begin r = 11'd0; pp = 11'd0; end
                        if (r > 11'd29 && r < 11'd38 && 20 * pp < 9 * (11'd38 - r))
                            dframe = (20 * pp + 20 >= 9 * (11'd38 - r)) ? 4'd1 : 4'd4;
                        u = ax + ay; v = (ax > ay) ? ax - ay : ay - ax;
                        if (u > 11'd41 && u < 11'd54 && 20 * v < 9 * (11'd54 - u))
                            dframe = (20 * v + 20 >= 9 * (11'd54 - u)) ? 4'd1 : 4'd4;
                    end
                end
            end
        end
    endfunction
    wire [21:0] hd2_c = dist2(hdx_c, hdy_c), hd2_l = dist2(hdx_l, hdy_l), hd2_r = dist2(hdx_r, hdy_r);
    wire hin_c = (hd2_c <= 22'd900), hin_l = (hd2_l <= 22'd900), hin_r = (hd2_r <= 22'd900);
    wire [10:0] hfx = (hin_c ? hdx_c : hin_l ? hdx_l : hdx_r) + 11'd24;   // 0..47 in the face box
    wire [10:0] hfy = (hin_c ? hdy_c : hin_l ? hdy_l : hdy_r) + 11'd24;
    wire [13:0] hsy_m = hfy[5:0] * 8'd171, hsx_m = hfx[5:0] * 8'd171;   // 2/3: 48 px -> 32 face pixels
    wire [3:0] hyd_fs  = hin_c ? 4'd12 : hin_l ? (4'd10 + {3'b0, hangry}) : (4'd8 + {3'b0, hangry});
    wire [4:0] hyd_row = hsy_m[12:8];
    wire [4:0] hyd_col = hsx_m[12:8];
    wire       hyd_in  = (hin_c || hin_l || hin_r) && hfx < 11'd48 && hfy < 11'd48;
    wire [3:0] hfr_c = dframe(hdx_c, hdy_c), hfr_l = dframe(hdx_l, hdy_l), hfr_r = dframe(hdx_r, hdy_r);
    wire [3:0] hframe = (hfr_c != 0) ? hfr_c : (hfr_l != 0) ? hfr_l : hfr_r;
    // the dragon's body at 3x: sprite pixel = offset / 3 (x * 171 >> 9 is exact for x < 96)
    wire [9:0]  hbx = qwx - boss_x + 10'd16, hby = qwy - boss_y + 10'd32;
    wire [16:0] hbx_m = hbx[6:0] * 10'd171, hby_m = hby[6:0] * 10'd171;
    wire [4:0]  hbsx = hbx_m[13:9], hbsy = hby_m[13:9];
    wire        hbody = (hbx < 10'd96) && (hby < 10'd96);
    wire       hydra_k = (boss_kind == 2'd0);
    // stage Q -> P registers: which face pixel / mane pixel / body pixel the next pixel shows
    reg [3:0] q_fs; reg [4:0] q_frow, q_fcol; reg q_fin;
    reg [3:0] q_hframe; reg q_hbody; reg [4:0] q_hbsx, q_hbsy;
    always @(posedge clk) begin
        q_fs   <= hydra_k ? hyd_fs  : bfs;
        q_frow <= hydra_k ? hyd_row : bf_row;
        q_fcol <= hydra_k ? hyd_col : bf_col;
        q_fin  <= hydra_k ? hyd_in  : ((boss_kind == 2'd2 || boss_kind == 2'd1) && bfx < 10'd48 && bfy < 10'd48);
        q_hframe <= hframe; q_hbody <= hbody; q_hbsx <= hbsx; q_hbsy <= hbsy;
    end
    wire [3:0] bfpx;
    face_rom u_face_b (.face(q_fs), .row(q_frow), .col(q_fcol), .px(bfpx));
    face_rom u_face1 (.face({1'b0, fsel1}), .row(fy1[4:0]), .col(fxm1), .px(fpx1));
    wire in_face0 = (fy0 < 10'd32) && (fx0 < 10'd32) && (fpx0 != 4'd0);
    wire in_face1 = (fy1 < 10'd32) && (fx1 < 10'd32) && (fpx1 != 4'd0);
    // ---- stage P: what each candidate shows at the next pixel (registered per candidate) ----
    reg [9:0]  dxc, dyc, dyt;
    reg [4:0]  dxm;
    reg [10:0] n_h, n_fl, n_gr, n_face;
    reg [76:0] n_id;
    reg [43:0] n_row, n_col, n_main, n_fs, n_fpx;
    reg [120:0] n_key;
    always @* begin
        n_h = 0; n_fl = 0; n_gr = 0; n_face = 0; n_id = 0; n_row = 0; n_col = 0; n_main = 0; n_fs = 0; n_fpx = 0; n_key = 0;
        dxc = 0; dyc = 0; dyt = 0; dxm = 0; k = 0;
        for (j = 0; j < 11; j = j + 1) begin
            h = 0; hid = 0; hrow = 0; hcol = 0; hmain = 0; hfl = 0; hgr = 0; hkey = 0; hface = 0; hfs = 0; hfpx = 0;
            if (j < 2) begin
                dxc = pwx - p_x_flat[10*j +: 10];
                dyc = pwy - p_y_flat[10*j +: 10];
                // a fallen partner (2 players) stays where he fell, drawn in grey
                hgr = p_down_flat[j];
                if (((p_alive_flat[j] && !p_blink_flat[j]) || p_down_flat[j]) && (j == 0 ? in_face0 : in_face1)) begin
                    // head: the face photo (the level-up face while levelling up)
                    h = 1; hface = 1; hfs = {1'b0, (j == 0) ? fsel0 : fsel1}; hfpx = (j == 0) ? fpx0 : fpx1;
                    hkey = {1'b0, p_y_flat[10*j +: 10]};
                end else if (((p_alive_flat[j] && !p_blink_flat[j]) || p_down_flat[j]) && dxc < 32 && dyc < 32 && dyc[4]) begin
                    // body: 32x32 chibi at 1x, lower two 16x16 parts,
                    // 45 + 4*outfit + 2*frame (+1 right half)
                    h = 1;
                    dxm = p_left_flat[j] ? 5'd31 - dxc[4:0] : dxc[4:0];
                    hid = 6'd45 + {1'b0, p_form_flat[3*j +: 2], 2'b0}
                          + {4'b0, p_move_flat[j] & frame_cnt[3], 1'b0} + {5'b0, dxm[4]};
                    hrow = dyc[3:0]; hcol = dxm[3:0];
                    hmain = (p_form_flat[3*j +: 3] == 3'd2) ? 3'd5 : {1'b0, p_form_flat[3*j +: 2]};
                    hkey = {1'b0, p_y_flat[10*j +: 10]};
                end
            end else if (j < 10) begin
                k = j - 2;
                dxc = pwx - e_x_flat[10*k +: 10];
                dyc = pwy - e_y_flat[10*k +: 10];
                if (e_alive_flat[k] && !e_summon_flat[k] && dxc < 32 && dyc < 32) begin
                    h = 1;
                    hid = enemy_sprite(e_type_flat[4*k +: 4], e_aux_flat[2*k +: 2],
                                       (e_type_flat[4*k +: 4] == 4'd3) ? frame_cnt[2] : frame_cnt[4] ^ k[0]);
                    hrow = dyc[4:1]; hcol = e_left_flat[k] ? 4'd15 - dxc[4:1] : dxc[4:1];
                    hmain = enemy_main(e_type_flat[4*k +: 4]);
                    hfl = e_flash_flat[k];
                    hkey = {1'b0, e_y_flat[10*k +: 10]};
                end
            end else begin
                dxc = pwx - boss_x;
                dyc = pwy - boss_y;
                dyt = pwy - boss_y + 10'd32;                         // Pelt is 32 px taller
                if (boss_alive && q_fin && bfpx != 4'd0) begin
                    // the photo faces (TA / golem / the hydra's three heads) on top of the body
                    h = 1; hface = 1; hfs = q_fs; hfpx = bfpx; hfl = boss_flash;
                    hkey = {1'b0, boss_y} + 11'd32;
                end else if (boss_alive && hydra_k && q_hframe != 4'd0) begin
                    // the Hydra's manes, spikes and horns (colours: face palette 13)
                    h = 1; hface = 1; hfs = 4'd13; hfpx = q_hframe; hfl = boss_flash;
                    hkey = {1'b0, boss_y} + 11'd32;
                end else if (boss_alive && hydra_k && q_hbody) begin
                    // the dragon at 3x: four 16x16 parts per frame, ids 33-36 (A) / 37-40 (B)
                    h = 1; hid = 7'd33 + {4'b0, frame_cnt[4], q_hbsy[4], q_hbsx[4]};
                    hrow = q_hbsy[3:0]; hcol = q_hbsx[3:0]; hmain = 4'd6; hfl = boss_flash;
                    hkey = {1'b0, boss_y} + 11'd32;
                end else if (boss_alive && boss_kind == 2'd2 && dxc < 64 && dyt < 96) begin
                    // 32x48 at 2x: six 16x16 parts per frame (rows of L R), ids 80-85 (A) / 86-91 (B)
                    h = 1; hid = 7'd80 + (frame_cnt[4] ? 7'd6 : 7'd0) + {4'b0, dyt[6:5], 1'b0} + {6'b0, dxc[5]};
                    hrow = dyt[4:1]; hcol = dxc[4:1]; hmain = 4'd8; hfl = boss_flash;   // burgundy scarf (coat in fixed greys)
                    hkey = {1'b0, boss_y} + 11'd32;
                end else if (boss_alive && boss_kind == 2'd1 && dxc < 64 && dyc < 64) begin
                    // The Ping, 32x32 at 2x: four 16x16 parts per frame (TL TR BL BR), ids 72-79 (stone grey)
                    h = 1; hid = 7'd72 + {4'b0, frame_cnt[4], dyc[5], dxc[5]};
                    hrow = dyc[4:1]; hcol = dxc[4:1]; hmain = 3'd7; hfl = boss_flash;
                    hkey = {1'b0, boss_y} + 11'd32;
                end
            end
            n_h[j] = h; n_fl[j] = hfl; n_gr[j] = hgr; n_face[j] = hface;
            n_id[7*j +: 7] = hid; n_row[4*j +: 4] = hrow; n_col[4*j +: 4] = hcol; n_main[4*j +: 4] = hmain;
            n_fs[4*j +: 4] = hfs; n_fpx[4*j +: 4] = hfpx; n_key[11*j +: 11] = hkey;
        end
    end
    reg [10:0] r_h, r_fl, r_gr, r_face;
    reg [76:0] r_id;
    reg [43:0] r_row, r_col, r_main, r_fs, r_fpx;
    reg [120:0] r_key;
    always @(posedge clk) begin
        r_h <= n_h; r_fl <= n_fl; r_gr <= n_gr; r_face <= n_face; r_id <= n_id;
        r_row <= n_row; r_col <= n_col; r_main <= n_main; r_fs <= n_fs; r_fpx <= n_fpx; r_key <= n_key;
    end
    // ---- stage A: keep the two front-most of the registered candidates ----
    always @* begin
        c1_hit = 0; c2_hit = 0; c1_id = 0; c2_id = 0; c1_row = 0; c1_col = 0; c2_row = 0; c2_col = 0;
        c1_main = 0; c2_main = 0; c1_flash = 0; c2_flash = 0; c1_key = 0; c2_key = 0; c1_grey = 0; c2_grey = 0;
        c1_face = 0; c2_face = 0; c1_fs = 0; c2_fs = 0; c1_fpx = 0; c2_fpx = 0;
        for (m = 0; m < 11; m = m + 1) begin
            if (r_h[m]) begin
                if (!c1_hit || r_key[11*m +: 11] > c1_key) begin
                    c2_hit = c1_hit; c2_id = c1_id; c2_row = c1_row; c2_col = c1_col; c2_main = c1_main; c2_flash = c1_flash; c2_grey = c1_grey; c2_key = c1_key;
                    c2_face = c1_face; c2_fs = c1_fs; c2_fpx = c1_fpx;
                    c1_hit = 1; c1_id = r_id[7*m +: 7]; c1_row = r_row[4*m +: 4]; c1_col = r_col[4*m +: 4]; c1_main = r_main[4*m +: 4];
                    c1_flash = r_fl[m]; c1_grey = r_gr[m]; c1_key = r_key[11*m +: 11];
                    c1_face = r_face[m]; c1_fs = r_fs[4*m +: 4]; c1_fpx = r_fpx[4*m +: 4];
                end else if (!c2_hit || r_key[11*m +: 11] > c2_key) begin
                    c2_hit = 1; c2_id = r_id[7*m +: 7]; c2_row = r_row[4*m +: 4]; c2_col = r_col[4*m +: 4]; c2_main = r_main[4*m +: 4];
                    c2_flash = r_fl[m]; c2_grey = r_gr[m]; c2_key = r_key[11*m +: 11];
                    c2_face = r_face[m]; c2_fs = r_fs[4*m +: 4]; c2_fpx = r_fpx[4*m +: 4];
                end
            end
        end
    end

    // ---------------- weapons held by the knights ----------------
    // Held at the hands, pointing left or right; aiming straight up (dir 4) or down
    // (dir 12) the picture is turned on its side (rows and columns swapped).
    reg       w_hit; reg [6:0] w_id; reg [3:0] w_row, w_col;
    reg [9:0] wdx, wdy, gx, gy;
    reg [3:0] wd;
    always @* begin
        w_hit = 0; w_id = 0; w_row = 0; w_col = 0; gx = 0; gy = 0; wd = 0; wdx = 0; wdy = 0;
        for (i = 1; i >= 0; i = i - 1) begin
            wd = p_dir_flat[4*i +: 4];
            if (wd == 4'd4) begin                                   // up: barrel up beside the head
                gx = p_left_flat[i] ? p_x_flat[10*i +: 10] - 10'd18 : p_x_flat[10*i +: 10] + 10'd18;
                gy = p_y_flat[10*i +: 10] - 10'd8;
            end else if (wd == 4'd12) begin                         // down: in front of the body
                gx = p_x_flat[10*i +: 10] + (p_left_flat[i] ? 10'd0 : 10'd12);
                gy = p_y_flat[10*i +: 10] + 10'd16;
            end else begin
                gx = p_left_flat[i] ? p_x_flat[10*i +: 10] - 10'd16 : p_x_flat[10*i +: 10] + 10'd16;
                gy = p_y_flat[10*i +: 10] + 10'd6;
            end
            wdx = wx - gx;
            wdy = wy - (gy + {9'b0, p_move_flat[i] & frame_cnt[3]});   // at the hero's hands
            if (p_alive_flat[i] && !p_blink_flat[i] && p_wpn_flat[3*i +: 3] != 3'd7 && wdx < 32 && wdy < 32) begin
                w_hit = 1; w_id = 6'd14 + {3'b0, p_wpn_flat[3*i +: 3]};
                if (wd == 4'd4) begin
                    w_row = p_left_flat[i] ? 4'd15 - wdx[4:1] : wdx[4:1]; w_col = 4'd15 - wdy[4:1];
                end else if (wd == 4'd12) begin
                    w_row = p_left_flat[i] ? wdx[4:1] : 4'd15 - wdx[4:1]; w_col = wdy[4:1];
                end else begin
                    w_row = wdy[4:1]; w_col = p_left_flat[i] ? 4'd15 - wdx[4:1] : wdx[4:1];
                end
            end
        end
    end

    // ---------------- items, door icons, HUD weapon icons (one sprite port) ----------------
    reg       it_hit; reg [6:0] it_id; reg [3:0] it_row, it_col; reg [2:0] it_main; reg it_dim;
    reg [9:0] idx_, idy_, ibob;
    reg       glow; reg [11:0] glow_c;
    reg [1:0] dside_st, dside_dst;
    always @* begin
        it_hit = 0; it_id = 0; it_row = 0; it_col = 0; it_main = 3'd7; it_dim = 0; glow = 0; glow_c = 0;
        ibob = {8'b0, (frame_cnt[5] ? ~frame_cnt[4:3] : frame_cnt[4:3])};
        if (y < 10'd32) begin
            // HUD weapon icons (P1 at x 140, P2 at x 340)
            for (i = 0; i < 2; i = i + 1) begin
                idx_ = x - (i ? 10'd340 : 10'd140);
                if ((i == 0 || two_p) && idx_ < 32 && p_wpn_flat[3*i +: 3] != 3'd7) begin
                    it_hit = 1; it_id = 6'd14 + {3'b0, p_wpn_flat[3*i +: 3]};
                    it_row = y[4:1]; it_col = idx_[4:1];
                end
            end
        end else begin
            for (i = 7; i >= 0; i = i - 1) begin
                idx_ = wx - i_x_flat[10*i +: 10];
                idy_ = wy - i_y_flat[10*i +: 10] + ((i_type_flat[3*i +: 3] == 3'd0 || i_type_flat[3*i +: 3] == 3'd1 ||
                                                    i_type_flat[3*i +: 3] == 3'd4) ? ibob : 10'd0);
                if (i_alive_flat[i] && i_type_flat[3*i +: 3] != 3'd7) begin
                    if (i_type_flat[3*i +: 3] <= 3'd1) begin               // orb / heart: 16x16
                        if (idx_ < 16 && idy_ < 16) begin
                            it_hit = 1; it_id = (i_type_flat[3*i +: 3] == 3'd0) ? 6'd21 : 6'd20;
                            it_row = idy_[3:0]; it_col = idx_[3:0];
                        end
                    end else if (idx_ < 32 && idy_ < 32) begin               // 32x32 items
                        it_hit = 1; it_row = idy_[4:1]; it_col = idx_[4:1];
                        case (i_type_flat[3*i +: 3])
                            3'd2: it_id = 6'd12;
                            3'd3: it_id = 6'd13;
                            3'd4: it_id = 6'd14 + {3'b0, i_data_flat[5*i +: 3]};
                            3'd6: begin it_id = 6'd22; it_dim = 1; end
                            default: it_id = 6'd22;
                        endcase
                    end
                    // golden glow ring around weapons on the floor
                    if (i_type_flat[3*i +: 3] == 3'd4) begin
                        idx_ = absd(wx, i_x_flat[10*i +: 10] + 10'd16);
                        idy_ = absd(wy, i_y_flat[10*i +: 10] + 10'd16);
                        if (odist(idx_, idy_) >= 10'd17 + {8'b0, frame_cnt[4:3]} && odist(idx_, idy_) < 10'd19 + {8'b0, frame_cnt[4:3]}) begin
                            glow = 1; glow_c = 12'hFD4;
                        end
                    end
                end
            end
            // icons on open doors: what lies behind (skull / chest / shrine / crown),
            // 16x16 drawn at 2x (32x32), bobbing so they catch the eye
            for (i = 0; i < 4; i = i + 1) begin
                dside_st  = door_state[2*i +: 2];
                dside_dst = door_dest[2*i +: 2];
                case (i)
                    0: begin                     // N: top of the room, or on the Common Room's back door
                        idx_ = wx - ((room_pic == 4'd4) ? 10'd368 : 10'd304);
                        idy_ = wy - ((room_pic == 4'd4) ? 10'd128 : 10'd34) + ibob;
                    end
                    1: begin idx_ = wx - 10'd604;      // E doorway of the picture
                             idy_ = wy - ((room_pic == 4'd1) ? 10'd272 : (room_pic == 4'd2) ? 10'd320 : 10'd240) + ibob; end
                    2: begin idx_ = wx - 10'd304; idy_ = wy - 10'd444 + ibob; end
                    default: begin idx_ = wx - 10'd4;  // W doorway of the picture
                             idy_ = wy - ((room_pic == 4'd1) ? 10'd380 : (room_pic == 4'd2) ? 10'd320 :
                                          (room_pic == 4'd3) ? 10'd400 : 10'd240) + ibob; end
                endcase
                if (dside_st == 2'd2 && idx_ < 32 && idy_ < 32) begin
                    it_hit = 1; it_row = idy_[4:1]; it_col = idx_[4:1];
                    case (dside_dst)
                        2'd0: it_id = 6'd23; 2'd1: it_id = 6'd12; 2'd2: it_id = 6'd22; default: it_id = 6'd24;
                    endcase
                end
            end
        end
    end

    // ---------------- bullets ----------------
    // Stage P works on the next pixel in groups of 8 bullets (the later bullet wins inside a
    // group); stage A picks the last group that hit.
    reg       pb_hit; reg [11:0] pb_c;
    reg       kb_hit; reg [11:0] kb_c;
    reg [2:0] pg_hit; reg [35:0] pg_c;          // player bullets: 3 groups
    reg [3:0] kg_hit; reg [47:0] kg_c;          // enemy bullets: 4 groups
    reg [9:0] bdx, bdy, pdx, pdy;
    reg [3:0] ad;
    always @* begin
        pb_hit = 0; pb_c = 0; kb_hit = 0; kb_c = 0; bdx = 0; bdy = 0; pdx = 0; pdy = 0; ad = 0;
        pg_hit = 0; pg_c = 0; kg_hit = 0; kg_c = 0;
        for (i = 0; i < 24; i = i + 1) begin
            bdx = pwx - b_x_flat[10*i +: 10];
            bdy = pwy - b_y_flat[10*i +: 10];
            if (b_alive_flat[i]) begin
                if (b_kind_flat[3*i +: 3] == 3'd3 || b_kind_flat[3*i +: 3] == 3'd4) begin
                    // 12x12: the power supply's lightning bolt (flickers left / right) or a giant orange
                    pdx = (b_kind_flat[3*i +: 3] == 3'd3 && frame_cnt[1]) ? 10'd11 - bdx : bdx;
                    if (bdx < 12 && bdy < 12 && pbul12(b_kind_flat[3*i] == 1'b0, pdx[3:0], bdy[3:0]) != 2'd0) begin
                        pb_hit = 1;
                        case ({b_kind_flat[3*i], pbul12(b_kind_flat[3*i] == 1'b0, pdx[3:0], bdy[3:0])})
                            3'b110:  pb_c = 12'h3DF;   // bolt edge
                            3'b111:  pb_c = 12'hEFF;   // bolt core
                            3'b001:  pb_c = 12'h4B3;   // orange leaf
                            3'b010:  pb_c = 12'hF82;   // orange
                            default: pb_c = 12'hFD8;   // shine
                        endcase
                    end
                end else if (bdx + 10'd4 < 10'd16 && bdy + 10'd4 < 10'd16 &&
                             pbul8(b_kind_flat[3*i +: 3], bdx[3:1] + 3'd2, bdy[3:1] + 3'd2) != 2'd0) begin
                    // 8x8 picture drawn at 2x (16x16) around the bullet's 8x8 hit box
                    pb_hit = 1;
                    case ({b_kind_flat[3*i +: 3], pbul8(b_kind_flat[3*i +: 3], bdx[3:1] + 3'd2, bdy[3:1] + 3'd2)})
                        5'b000_01: pb_c = 12'h210;     // ant: legs
                        5'b000_10: pb_c = 12'h732;     //      body
                        5'b000_11: pb_c = 12'hE85;     //      shine
                        5'b001_01: pb_c = 12'hF92;     // goose: beak
                        5'b001_10: pb_c = 12'h99A;     //        shadow
                        5'b001_11: pb_c = 12'hFFF;     //        feathers
                        5'b010_10: pb_c = 12'hE33;     // multimeter spark: red probe tips
                        5'b010_11: pb_c = 12'hFF8;     //                   spark
                        5'b101_10: pb_c = 12'h1A3;     // oscilloscope trace: glow
                        default:   pb_c = 12'h6F6;     //                     trace
                    endcase
                end
            end
            if (i % 8 == 7) begin                        // close a group of 8
                pg_hit[i / 8] = pb_hit; pg_c[12*(i / 8) +: 12] = pb_c; pb_hit = 0; pb_c = 0;
            end
        end
        for (i = 0; i < 32; i = i + 1) begin
            bdx = pwx - k_x_flat[10*i +: 10];
            bdy = pwy - k_y_flat[10*i +: 10];
            if (k_alive_flat[i] && k_pz_flat[3*i +: 3] == 3'd2) begin
                // whole pizza: a 12x12 design drawn at 2x (24x24) around its 12x12 hit box
                pdx = pwx - k_x_flat[10*i +: 10] + 10'd6; pdy = pwy - k_y_flat[10*i +: 10] + 10'd6;
                ad = (pdx[4:1] < 6 ? 4'd5 - pdx[4:1] : pdx[4:1] - 4'd6) + (pdy[4:1] < 6 ? 4'd5 - pdy[4:1] : pdy[4:1] - 4'd6);
                if (pdx < 24 && pdy < 24 && ad <= 4'd7) begin
                    kb_hit = 1;
                    kb_c = (ad == 4'd7) ? 12'h731 : (ad == 4'd6) ? 12'hC73 :
                           ((pdx[4:1] == 4'd3 && pdy[4:1] == 4'd4) || (pdx[4:1] == 4'd7 && pdy[4:1] == 4'd3) ||
                            (pdx[4:1] == 4'd5 && pdy[4:1] == 4'd7) || (pdx[4:1] == 4'd8 && pdy[4:1] == 4'd7) ||
                            (pdx[4:1] == 4'd4 && pdy[4:1] == 4'd8)) ? 12'hC22 : 12'hFD5;
                end
            end else if (k_alive_flat[i] && k_pz_flat[3*i +: 3] == 3'd1) begin
                // pizza slice: an 8x8 design drawn at 2x (16x16) around its 8x8 hit box; flips as it spins
                pdx = pwx - k_x_flat[10*i +: 10] + 10'd4; pdy = pwy - k_y_flat[10*i +: 10] + 10'd4;
                if (pdx < 16 && pdy < 16 && slice_px(pdx[3:1], frame_cnt[2] ? 3'd7 - pdy[3:1] : pdy[3:1]) != 2'd0) begin
                    kb_hit = 1;
                    case (slice_px(pdx[3:1], frame_cnt[2] ? 3'd7 - pdy[3:1] : pdy[3:1]))
                        2'd1:    kb_c = 12'hB62;     // crust
                        2'd2:    kb_c = 12'hFD5;     // cheese
                        default: kb_c = 12'hC22;     // pepperoni
                    endcase
                end
            end else if (k_alive_flat[i] && k_pz_flat[3*i +: 3] == 3'd4) begin
                // void orb, 16x16 around its 12x12 hit box: black core, purple ring, a glint that turns
                pdx = pwx - k_x_flat[10*i +: 10] + 10'd2; pdy = pwy - k_y_flat[10*i +: 10] + 10'd2;
                ad = (pdx[3:0] < 8 ? 4'd7 - pdx[3:0] : pdx[3:0] - 4'd8) + (pdy[3:0] < 8 ? 4'd7 - pdy[3:0] : pdy[3:0] - 4'd8);
                if (pdx < 16 && pdy < 16 && ad <= 4'd9) begin
                    kb_hit = 1;
                    kb_c = (ad <= 4'd3) ? 12'h102 : (ad <= 4'd6) ? 12'h52A :
                           ((pdx[3:2] == frame_cnt[4:3] && pdy[3:2] == ~frame_cnt[4:3]) ? 12'hFDF : 12'hB6F);
                end
            end else if (k_alive_flat[i] && k_pz_flat[3*i +: 3] == 3'd3) begin
                // rock from the golem's ground slam
                if (bdx < 8 && bdy < 8 && bmask8(bdx[2:0], bdy[2:0])) begin
                    kb_hit = 1;
                    kb_c = (bdx[2:1] == 2'd1 && bdy[2:1] == 2'd1) ? 12'hCCB : (bdy[2:1] == 2'd3 || bdx[2:1] == 2'd3) ? 12'h665 : 12'h998;
                end
            end else if (k_alive_flat[i]) begin
                if (k_big_flat[i]) begin
                    ad = (bdx[3:0] < 6 ? 4'd5 - bdx[3:0] : bdx[3:0] - 4'd6) + (bdy[3:0] < 6 ? 4'd5 - bdy[3:0] : bdy[3:0] - 4'd6);
                    if (bdx < 12 && bdy < 12 && ad <= 4'd7) begin
                        kb_hit = 1; kb_c = (ad <= 4'd2) ? 12'hFDF : (ad <= 4'd5) ? 12'hC5F : 12'h82C;
                    end
                end else if (bdx < 8 && bdy < 8 && bmask8(bdx[2:0], bdy[2:0])) begin
                    kb_hit = 1;
                    kb_c = (bdx[2:1] == 2'd1 || bdx[2:1] == 2'd2) && (bdy[2:1] == 2'd1 || bdy[2:1] == 2'd2) ? 12'hFDE : 12'hF36;
                end
            end
            if (i % 8 == 7) begin
                kg_hit[i / 8] = kb_hit; kg_c[12*(i / 8) +: 12] = kb_c; kb_hit = 0; kb_c = 0;
            end
        end
    end
    reg [2:0] pg_hit_r; reg [35:0] pg_c_r; reg [3:0] kg_hit_r; reg [47:0] kg_c_r;
    always @(posedge clk) begin
        pg_hit_r <= pg_hit; pg_c_r <= pg_c; kg_hit_r <= kg_hit; kg_c_r <= kg_c;
    end
    reg       pb_hit_a, kb_hit_a; reg [11:0] pb_c_a, kb_c_a;
    always @* begin
        pb_hit_a = |pg_hit_r;
        pb_c_a = pg_hit_r[2] ? pg_c_r[35:24] : pg_hit_r[1] ? pg_c_r[23:12] : pg_c_r[11:0];
        kb_hit_a = |kg_hit_r;
        kb_c_a = kg_hit_r[3] ? kg_c_r[47:36] : kg_hit_r[2] ? kg_c_r[35:24] : kg_hit_r[1] ? kg_c_r[23:12] : kg_c_r[11:0];
    end

    // ---------------- particles and effects ----------------
    // Stage P works on the next pixel in 5 groups (later effects win); stage A picks the
    // last group that hit.
    reg       fx_hit; reg [11:0] fx_c;
    reg [4:0] fg_hit; reg [59:0] fg_c;
    reg [9:0] fdx, fdy, fd, fr;
    always @* begin
        fx_hit = 0; fx_c = 0; fdx = 0; fdy = 0; fd = 0; fr = 0; fg_hit = 0; fg_c = 0;   // defaults: no latches
        // summoning circles under enemies that are appearing
        for (i = 0; i < 8; i = i + 1) begin
            fdx = absd(pwx, e_x_flat[10*i +: 10] + 10'd16);
            fdy = absd(pwy, e_y_flat[10*i +: 10] + 10'd20);
            fd  = odist(fdx, {fdy[8:0], 1'b0} > 10'd1000 ? 10'd1000 : {fdy[8:0], 1'b0});
            if (e_alive_flat[i] && e_summon_flat[i]) begin
                if (fd >= 10'd13 && fd < 10'd16) begin fx_hit = 1; fx_c = 12'hC6F; end
                else if (fd < 10'd13 && (fdx[2:0] == frame_cnt[2:0] || fdy[2:0] == frame_cnt[3:1])) begin fx_hit = 1; fx_c = 12'h93D; end
            end
        end
        // revive bar over a fallen partner: fills while the other player stands next to him
        for (i = 0; i < 2; i = i + 1) begin
            fdx = pwx - p_x_flat[10*i +: 10] - 10'd1;
            fdy = pwy - p_y_flat[10*i +: 10] + 10'd24;
            if (p_down_flat[i] && fdx < 10'd30 && fdy < 10'd5) begin
                fx_hit = 1;
                if (fdy == 10'd0 || fdy == 10'd4 || fdx == 10'd0 || fdx == 10'd29) fx_c = 12'h111;
                else if (fdx < {5'b0, p_rev_flat[7*i +: 7]} / 4) fx_c = 12'h4E5;
                else fx_c = frame_cnt[4] ? 12'hE44 : 12'h633;        // empty: blinks red, asking for help
            end
        end
        fg_hit[0] = fx_hit; fg_c[11:0] = fx_c; fx_hit = 0; fx_c = 0;   // close group 0
        // Pelt's well: a black core, a swirling purple ring, rings that close in
        if (gw_on) begin
            fdx = absd(pwx, gw_x); fdy = absd(pwy, gw_y);
            fd  = odist(fdx, fdy);
            if (fd < 10'd13) begin fx_hit = 1; fx_c = 12'h000; end
            else if (fd < 10'd16) begin fx_hit = 1; fx_c = 12'h306; end
            else if (fd < 10'd30 && ((fdx[3:1] ^ fdy[3:1] ^ frame_cnt[3:1]) == 3'd0 || fdx[2:1] == fdy[2:1])) begin
                fx_hit = 1; fx_c = (fd < 10'd22) ? 12'h93D : 12'h62A;
            end else if ((fd[6:1] == ~frame_cnt[5:0] || fd[6:1] == ~frame_cnt[5:0] + 6'd32) && fd >= 10'd30 && fd < 10'd96 && (fdx[1] ^ fdy[1])) begin
                fx_hit = 1; fx_c = 12'hB8F;                       // pull rings moving in
            end
        end
        // gravity-crush marks: a dark dithered circle with a red rim; white rim just before the slam
        for (i = 0; i < 4; i = i + 1) begin
            if (gc_on[i]) begin
                fdx = absd(pwx, gc_x_flat[10*i +: 10]); fdy = absd(pwy, gc_y_flat[10*i +: 10]);
                fd  = odist(fdx, {fdy[8:0], 1'b0} > 10'd1000 ? 10'd1000 : {fdy[8:0], 1'b0});   // flattened (seen from above)
                if (fd >= 10'd24 && fd < 10'd28) begin
                    fx_hit = 1; fx_c = gc_soon[i] ? (frame_cnt[1] ? 12'hFFF : 12'hF44) : (frame_cnt[3] ? 12'hE33 : 12'h922);
                end else if (fd < 10'd24 && (pwx[0] ^ pwy[0])) begin
                    fx_hit = 1; fx_c = gc_soon[i] ? 12'h711 : 12'h324;
                end
            end
        end
        fg_hit[1] = fx_hit; fg_c[23:12] = fx_c; fx_hit = 0; fx_c = 0;   // close group 1
        // portal: animated rainbow tunnel
        for (i = 0; i < 8; i = i + 1) begin
            fdx = absd(pwx, i_x_flat[10*i +: 10] + 10'd16);
            fdy = absd(pwy, i_y_flat[10*i +: 10] + 10'd16);
            fd  = odist(fdx, fdy);
            if (i_alive_flat[i] && i_type_flat[3*i +: 3] == 3'd7 && fd < 10'd30) begin
                fx_hit = 1;
                fx_c = (fd[1:0] == 2'd0) ? 12'hFFF : rainbow(fd[4:2] - frame_cnt[4:2]);
                if (fd < 10'd6) fx_c = 12'hFFF;
            end
        end
        // muzzle flash at the gun barrel
        for (i = 0; i < 2; i = i + 1) begin
            fdx = absd(pwx, p_left_flat[i] ? p_x_flat[10*i +: 10] - 10'd12 : p_x_flat[10*i +: 10] + 10'd44);
            fdy = absd(pwy, p_y_flat[10*i +: 10] + 10'd20);
            if (p_alive_flat[i] && p_muz_flat[i] && odist(fdx, fdy) < 10'd6) begin
                fx_hit = 1; fx_c = (odist(fdx, fdy) < 10'd3) ? 12'hFFF : 12'hFE6;
            end
        end
        // levels: a spinning aura at LV3, a rainbow pillar while levelling up
        for (i = 0; i < 2; i = i + 1) begin
            fdx = absd(pwx, p_x_flat[10*i +: 10] + 10'd16);
            fdy = absd(pwy, p_y_flat[10*i +: 10] + 10'd8);           // middle of head + body
            fd  = odist(fdx, fdy);
            if (p_alive_flat[i] && p_tr_flat[i]) begin
                if (fdx < 10'd14 && (pwy < p_y_flat[10*i +: 10] - 10'd16) && ((pwy + {2'b0, frame_cnt}) & 10'h8) != 0) begin   // above the head
                    fx_hit = 1; fx_c = rainbow(pwy[5:3] + frame_cnt[2:0]);           // light pillar
                end
                if (fd >= 10'd28 + {7'b0, frame_cnt[2:0]} && fd < 10'd31 + {7'b0, frame_cnt[2:0]}) begin
                    fx_hit = 1; fx_c = 12'hFFF;
                end
            end else if (p_alive_flat[i] && p_form_flat[3*i +: 3] == 3'd2 &&
                         fd >= 10'd26 && fd < 10'd28 && ((pwx + pwy + {1'b0, frame_cnt, 1'b0}) & 10'h8) != 0) begin
                fx_hit = 1;                                        // LV3: a gold aura
                fx_c = frame_cnt[3] ? 12'hFD4 : 12'hF62;
            end
        end
        fg_hit[2] = fx_hit; fg_c[35:24] = fx_c; fx_hit = 0; fx_c = 0;   // close group 2
        // particles: sparks and expanding rings
        for (i = 0; i < 16; i = i + 1) begin
            if (f_alive_flat[i]) begin
                fdx = absd(pwx, f_x_flat[10*i +: 10]);
                fdy = absd(pwy, f_y_flat[10*i +: 10]);
                fd  = odist(fdx, fdy);
                case (f_kind_flat[2*i +: 2])
                    2'd0: if (fdx < 2 || (fdx < 3 && fdy < 2)) begin
                        if (fdy < 3) begin
                            fx_hit = 1;
                            fx_c = fxcol(f_col_flat[4*i +: 4], i[2:0] + frame_cnt[2:0]);
                            if (f_life_flat[5*i +: 5] < 5'd4) fx_c = halfc(fx_c);
                        end
                    end
                    2'd1: begin
                        fr = {5'b0, 5'd15 - f_life_flat[5*i +: 5]};
                        fr = fr + {fr[8:0], 1'b0};                       // radius = 3 * age
                        if (fd <= fr && fd + 10'd3 > fr) begin
                            fx_hit = 1; fx_c = fxcol(f_col_flat[4*i +: 4], fd[4:2] + frame_cnt[2:0]);
                        end
                    end
                    default: begin
                        fr = {3'b0, 5'd25 - f_life_flat[5*i +: 5], 2'b0};   // radius = 4 * age
                        if (fd <= fr && fd + 10'd4 > fr) begin
                            fx_hit = 1; fx_c = rainbow(fd[5:3] + frame_cnt[2:0]);
                        end
                    end
                endcase
            end
            if (i == 7) begin
                fg_hit[3] = fx_hit; fg_c[47:36] = fx_c; fx_hit = 0; fx_c = 0;   // close group 3
            end
        end
        fg_hit[4] = fx_hit; fg_c[59:48] = fx_c;                                // close group 4
    end
    reg [4:0] fg_hit_r; reg [59:0] fg_c_r;
    always @(posedge clk) begin fg_hit_r <= fg_hit; fg_c_r <= fg_c; end
    reg fx_hit_a; reg [11:0] fx_c_a;
    always @* begin
        fx_hit_a = |fg_hit_r;
        fx_c_a = fg_hit_r[4] ? fg_c_r[59:48] : fg_hit_r[3] ? fg_c_r[47:36] : fg_hit_r[2] ? fg_c_r[35:24] :
                 fg_hit_r[1] ? fg_c_r[23:12] : fg_c_r[11:0];
    end

    // ---------------- HUD (top strip, not shaken) ----------------
    reg       hud; reg [11:0] hud_c;
    reg [9:0] hx;
    reg [7:0] en;
    // EXP bar width (0..96): LV1 0-11 EXP, LV2 12-59 EXP, LV3 from 60
    // (each player has his own bar)
    reg [7:0] ex_i, exp_d; reg [9:0] exp_w;
    always @* begin
        hud = (y < 10'd32); hud_c = 12'h112;
        if (y == 10'd31) hud_c = 12'h446;
        for (i = 0; i < 2; i = i + 1) begin
            hx = x - (i ? 10'd200 : 10'd0);
            en = p_en_flat[8*i +: 8];
            ex_i  = exp_in[8*i +: 8];
            exp_d = ex_i - 8'd25;                                    // LV2 at 25 EXP, LV3 at 100
            exp_w = (ex_i >= 8'd100) ? 10'd96 : (ex_i >= 8'd25) ? {2'b0, exp_d} + {4'b0, exp_d[7:2]} : {ex_i[7:0], 2'b0};
            if ((i == 0 || two_p) && hx < 10'd196 && state != ST_TITLE) begin
                // panel frame
                if (hx >= 10'd4 && hx < 10'd136 && y >= 10'd2 && y < 10'd30) hud_c = 12'h223;
                // HP (red), shield (grey), energy (blue)
                if (hx >= 10'd28 && hx < 10'd124 && y >= 10'd4 && y < 10'd10)
                    hud_c = ((hx - 10'd28) >> 4 < {7'b0, p_hp_flat[3*i +: 3]}) ? ((hx[3:0] == 4'd11) ? 12'h811 : 12'hE33) : 12'h411;
                if (hx >= 10'd28 && hx < 10'd124 && y >= 10'd13 && y < 10'd19)
                    hud_c = ((hx - 10'd28) < ({3'b0, p_sh_flat[3*i +: 3], 4'b0} + {4'b0, p_sh_flat[3*i +: 3], 3'b0})) ?
                            ((hx == 10'd51 || hx == 10'd75 || hx == 10'd99) ? 12'h667 : 12'hBBC) : 12'h334;
                if (hx >= 10'd28 && hx < 10'd128 && y >= 10'd22 && y < 10'd28)
                    hud_c = ((hx - 10'd28) < {3'b0, en[7:1]}) ? ((y == 10'd22) ? 12'hAEF : 12'h4AF) : 12'h123;
                // EXP to the next level (gold strip under the bars; full and flashing at LV3)
                if (hx >= 10'd28 && hx < 10'd124 && y >= 10'd29 && y < 10'd31)
                    hud_c = ((hx - 10'd28) < exp_w) ? ((ex_i >= 8'd100 && frame_cnt[4]) ? 12'hFFA : 12'hFC3) : 12'h332;
                // label dots
                if (hx >= 10'd10 && hx < 10'd22 && y >= 10'd4 && y < 10'd10)  hud_c = 12'hE33;
                if (hx >= 10'd10 && hx < 10'd22 && y >= 10'd13 && y < 10'd19) hud_c = 12'hBBC;
                if (hx >= 10'd10 && hx < 10'd22 && y >= 10'd22 && y < 10'd28) hud_c = 12'h4AF;
                if (hx >= 10'd6 && hx < 10'd8 && y >= 10'd4 && y < 10'd28) hud_c = i ? 12'hF84 : 12'h48E;
                // weapon box
                if (hx >= 10'd138 && hx < 10'd174 && (y == 10'd1 || y == 10'd30 || hx == 10'd138 || hx == 10'd173) && y < 10'd31)
                    hud_c = 12'h889;
            end
        end
    end

    // ---------------- text ----------------
    // small text: 8x8 font x2 -> 16x16 cells, grid starts at y = 8
    // big text  : 8x8 font x4 -> 32x32 cells, optional 16 px offset to centre odd lengths
    wire [9:0] ys    = y - 10'd8;
    wire [5:0] s_col = x[9:4];
    wire [4:0] s_row = ys[8:4];
    // title screen, lower part: text lines every 24 px from y = 288 (16 px of text +
    // 8 px gap), so the controls table is easy to read. tl_k = line, tl_gy = glyph row
    wire [9:0] tly  = y - 10'd288;
    reg  [2:0] tl_k; reg [1:0] tl_r;
    always @* begin
        case (tly[7:3])
            5'd0,  5'd1,  5'd2:  begin tl_k = 3'd0; tl_r = tly[7:3] - 5'd0;  end
            5'd3,  5'd4,  5'd5:  begin tl_k = 3'd1; tl_r = tly[7:3] - 5'd3;  end
            5'd6,  5'd7,  5'd8:  begin tl_k = 3'd2; tl_r = tly[7:3] - 5'd6;  end
            5'd9,  5'd10, 5'd11: begin tl_k = 3'd3; tl_r = tly[7:3] - 5'd9;  end
            5'd12, 5'd13, 5'd14: begin tl_k = 3'd4; tl_r = tly[7:3] - 5'd12; end
            5'd15, 5'd16, 5'd17: begin tl_k = 3'd5; tl_r = tly[7:3] - 5'd15; end
            5'd18, 5'd19, 5'd20: begin tl_k = 3'd6; tl_r = tly[7:3] - 5'd18; end
            default:             begin tl_k = 3'd7; tl_r = tly[7:3] - 5'd21; end
        endcase
    end
    wire       tl_on = (y >= 10'd288) && (tl_r != 2'd2);
    wire [2:0] tl_gy = {tl_r[0], tly[2:1]};
    reg        b_odd;
    wire [9:0] xb    = x - (b_odd ? 10'd16 : 10'd0);
    wire [4:0] b_col = xb[9:5];
    wire [3:0] b_row = y[8:5];

    reg [7:0]  s_ch; reg [11:0] s_color;
    reg [7:0]  b_ch; reg [11:0] b_color; reg b_rain;
    reg        hp_bar;  reg [11:0] hp_bar_c;
    reg [2:0]  bw; reg [1:0] blv;
    always @* begin
        s_ch = 0; s_color = 12'hEEF; b_ch = 0; b_color = 12'hFC3; b_rain = 0; b_odd = 0;
        hp_bar = 0; hp_bar_c = 0;
        bw = banner_arg[2:0]; blv = banner_arg[4:3];
        case (state)
        ST_TITLE: begin
            b_odd = 1;                                           // 13 letters: centre with a half-cell offset
            if (b_row == 4'd2 && b_col >= 3 && b_col < 16) begin b_ch = sch("PEEPAT KNIGHT", 13, b_col - 3); b_rain = 1; end
            if (s_row == 5'd7 && s_col >= 11 && s_col < 29) begin s_ch = sch("PEEPAT CPE JOURNEY", 18, s_col - 11); s_color = 12'h99A; end
            // lower part: 8 lines, 24 px apart (tl_k)
            //   0 PRESS FIRE TO START
            //   1      P1 KEYS  P1 BOARD    P2
            //   2 MOVE W A S D  BTNU/D/L/R  ARROWS
            //   3 FIRE SPACE    BTNC        NUM1 OR /      (P2: keys after OR are for
            //   4 SWAP E        SW14        NUM2 OR .       keyboards without a numpad)
            //   5 DASH L-SHIFT  SW15        NUM3 OR RSHIFT
            //   6 SW0 2 PLAYERS  SW1 AUTO-AIM  ESC PAUSE
            //   7 HI-SCORE 0000
            if (tl_on) begin
                case (tl_k)
                    3'd0: if (s_col >= 10 && s_col < 29 && frame_cnt[5]) s_ch = sch("PRESS FIRE TO START", 19, s_col - 10);
                    3'd1: begin
                        if (s_col >= 6 && s_col < 13)  begin s_ch = sch("P1 KEYS", 7, s_col - 6);   s_color = 12'hF96; end
                        if (s_col >= 14 && s_col < 22) begin s_ch = sch("P1 BOARD", 8, s_col - 14); s_color = 12'hF96; end
                        if (s_col >= 25 && s_col < 27) begin s_ch = sch("P2", 2, s_col - 25);       s_color = 12'h7CF; end
                    end
                    3'd6: begin
                        if (s_col >= 1 && s_col < 14)  begin s_ch = sch("SW0 2 PLAYERS", 13, s_col - 1);  s_color = 12'h99A; end
                        if (s_col >= 15 && s_col < 27) begin s_ch = sch("SW1 AUTO-AIM", 12, s_col - 15); s_color = 12'h99A; end
                        if (s_col >= 29 && s_col < 38) begin s_ch = sch("ESC PAUSE", 9, s_col - 29);     s_color = 12'h99A; end
                    end
                    3'd7: begin
                        if (s_col >= 13 && s_col < 22) begin s_ch = sch("HI-SCORE ", 9, s_col - 13); s_color = 12'h99A; end
                        if (s_col >= 22 && s_col < 26) begin s_ch = digit(hiscore[4*(25 - s_col) +: 4]); s_color = 12'hFC3; end
                    end
                    default: begin                                     // the four control lines
                        if (s_col >= 1 && s_col < 5) begin
                            s_color = 12'h99A;
                            case (tl_k)
                                3'd2:    s_ch = sch("MOVE", 4, s_col - 1);
                                3'd3:    s_ch = sch("FIRE", 4, s_col - 1);
                                3'd4:    s_ch = sch("SWAP", 4, s_col - 1);
                                default: s_ch = sch("DASH", 4, s_col - 1);
                            endcase
                        end
                        if (s_col >= 6 && s_col < 13) begin
                            s_color = 12'hFCA;
                            case (tl_k)
                                3'd2:    s_ch = sch("W A S D", 7, s_col - 6);
                                3'd3:    s_ch = sch("SPACE  ", 7, s_col - 6);
                                3'd4:    s_ch = sch("E      ", 7, s_col - 6);
                                default: s_ch = sch("L-SHIFT", 7, s_col - 6);
                            endcase
                        end
                        if (s_col >= 14 && s_col < 24) begin
                            s_color = 12'hFCA;
                            case (tl_k)
                                3'd2:    s_ch = sch("BTNU/D/L/R", 10, s_col - 14);
                                3'd3:    s_ch = sch("BTNC      ", 10, s_col - 14);
                                3'd4:    s_ch = sch("SW14      ", 10, s_col - 14);
                                default: s_ch = sch("SW15      ", 10, s_col - 14);
                            endcase
                        end
                        if (s_col >= 25 && s_col < 39) begin
                            s_color = 12'hAEF;
                            case (tl_k)
                                3'd2:    s_ch = sch("ARROWS        ", 14, s_col - 25);
                                3'd3:    s_ch = sch("NUM1 OR /     ", 14, s_col - 25);
                                3'd4:    s_ch = sch("NUM2 OR .     ", 14, s_col - 25);
                                default: s_ch = sch("NUM3 OR RSHIFT", 14, s_col - 25);
                            endcase
                        end
                    end
                endcase
            end
        end
        default: begin
            // ---- HUD: floor-room and score ----
            if (s_row == 5'd0) begin
                if (s_col == 6'd26) begin s_ch = digit(floor_n);           s_color = 12'hFC3; end
                if (s_col == 6'd27) begin s_ch = 8'h2D;                    s_color = 12'hFC3; end
                if (s_col == 6'd28) begin s_ch = digit({1'b0, room_idx});  s_color = 12'hFC3; end
                if (s_col >= 30 && s_col < 35) s_ch = sch("SCORE", 5, s_col - 30);
                if (s_col >= 35 && s_col < 39) begin s_ch = digit(score[4*(38 - s_col) +: 4]); s_color = 12'hFC3; end
                if (!two_p && auto_aim && s_col >= 13 && s_col < 21) begin s_ch = sch("AUTO-AIM", 8, s_col - 13); s_color = 12'h667; end
                if (!two_p && s_col >= 22 && s_col < 24) begin s_ch = sch("LV", 2, s_col - 22); s_color = 12'hFC3; end
                if (!two_p && s_col == 6'd24) begin
                    s_ch = digit((exp_in[7:0] >= 8'd100) ? 4'd3 : (exp_in[7:0] >= 8'd25) ? 4'd2 : 4'd1); s_color = 12'hFC3;
                end
            end
            // weapon level in the HUD
            if (y >= 10'd8 && y < 10'd24) begin
                if (s_col == 6'd11 && p_wpn_flat[2:0] != 3'd7) begin s_ch = digit({2'b0, p_wlv_flat[1:0]} + 4'd1); s_color = 12'hFE6; end
                if (two_p && s_col == 6'd24 && p_wpn_flat[5:3] != 3'd7) begin s_ch = digit({2'b0, p_wlv_flat[3:2]} + 4'd1); s_color = 12'hFE6; end
            end
            // ---- boss health bar ----
            if (boss_alive && state == ST_PLAY) begin
                if (boss_kind == 2'd1) begin
                    if (s_row == 5'd27 && s_col >= 16 && s_col < 24) begin s_ch = sch("THE PING", 8, s_col - 16); s_color = 12'hFB6; end
                end else if (boss_kind == 2'd2) begin
                    if (s_row == 5'd27 && s_col >= 18 && s_col < 22) begin s_ch = sch("PELT", 4, s_col - 18); s_color = 12'hC9F; end
                end else
                    if (s_row == 5'd27 && s_col >= 13 && s_col < 26) begin s_ch = sch("THE CPE HYDRA", 13, s_col - 13); s_color = 12'hF8A; end
                if (y >= 10'd466 && y < 10'd474 && x >= 10'd160 && x < 10'd480) begin
                    hp_bar = 1;
                    hp_bar_c = (({1'b0, x - 10'd160} * {1'b0, boss_maxhp}) < ({1'b0, boss_hp, 8'b0} + {3'b0, boss_hp, 6'b0})) ?
                               ((y == 10'd466) ? 12'hF9A : 12'hE24) : 12'h301;
                    if (x == 10'd160 || x == 10'd479 || y == 10'd466 || y == 10'd473) hp_bar_c = (y == 10'd466) ? hp_bar_c : 12'hFFF;
                end
            end
            // ---- banners ----
            if (state == ST_PLAY && banner_t != 0 && !menu_on) begin
                case (banner_kind)
                3'd1: begin                                     // room "1-3"
                    b_odd = 1;
                    if (b_row == 4'd4 && b_col >= 8 && b_col < 11)
                        b_ch = (b_col == 8) ? digit(floor_n) : (b_col == 9) ? 8'h2D : digit({1'b0, room_idx});
                end
                3'd2: begin                                     // boss
                    b_odd = (boss_kind == 2'd0);           // even-length names sit on whole columns
                    if (boss_kind == 2'd1) begin
                        if (b_row == 4'd4 && b_col >= 6 && b_col < 14) begin b_ch = sch("THE PING", 8, b_col - 6); b_color = 12'hFA4; end
                    end else if (boss_kind == 2'd2) begin
                        if (b_row == 4'd4 && b_col >= 8 && b_col < 12) begin b_ch = sch("PELT", 4, b_col - 8); b_color = 12'hB8F; end
                    end else
                        if (b_row == 4'd4 && b_col >= 3 && b_col < 16) begin b_ch = sch("THE CPE HYDRA", 13, b_col - 3); b_color = 12'hF6A; end
                    if (s_row == 5'd6 && s_col >= 16 && s_col < 24 && frame_cnt[3]) begin s_ch = sch("! BOSS !", 8, s_col - 16); s_color = 12'hF44; end
                end
                3'd3: begin b_odd = 1; if (b_row == 4'd4 && b_col >= 5 && b_col < 14) begin b_ch = sch("TREASURE!", 9, b_col - 5); b_rain = 1; end end
                3'd4: begin if (b_row == 4'd4 && b_col >= 7 && b_col < 13) begin b_ch = sch("SHRINE", 6, b_col - 7); b_color = 12'h8EF; end
                            if (s_row == 5'd10 && s_col >= 12 && s_col < 28) begin s_ch = sch("TOUCH TO RESTORE", 16, s_col - 12); s_color = 12'h8EF; end end
                3'd5: begin                                     // weapon name, rainbow
                    b_rain = 1;
                    case (bw)
                        3'd0: begin b_odd = 1; if (b_row == 4'd4 && b_col >= 6 && b_col < 13) b_ch = sch("ANT GUN", 7, b_col - 6); end
                        3'd1: begin b_odd = 1; if (b_row == 4'd4 && b_col >= 5 && b_col < 14) b_ch = sch("GOOSE GUN", 9, b_col - 5); end
                        3'd2: begin b_odd = 0; if (b_row == 4'd4 && b_col >= 5 && b_col < 15) b_ch = sch("MULTIMETER", 10, b_col - 5); end
                        3'd3: begin b_odd = 0; if (b_row == 4'd4 && b_col >= 4 && b_col < 16) b_ch = sch("POWER SUPPLY", 12, b_col - 4); end
                        3'd4: begin b_odd = 0; if (b_row == 4'd4 && b_col >= 4 && b_col < 16) b_ch = sch("ORANGE STAFF", 12, b_col - 4); end
                        default: begin b_odd = 0; if (b_row == 4'd4 && b_col >= 4 && b_col < 16) b_ch = sch("OSCILLOSCOPE", 12, b_col - 4); end
                    endcase
                    if (s_row == 5'd10 && s_col >= 17 && s_col < 23) begin
                        s_ch = (s_col == 6'd22) ? digit({2'b0, blv} + 4'd1) : sch("LEVEL ", 6, s_col - 17);
                        s_color = rainbow(s_col[2:0] + frame_cnt[3:1]);
                    end
                end
                3'd6: begin if (b_row == 4'd4 && b_col >= 7 && b_col < 13) begin b_ch = sch("CLEAR!", 6, b_col - 7); b_color = 12'h8F8; end end
                4'd8: begin                                     // transformation!
                    if (b_row == 4'd4 && b_col >= 5 && b_col < 15) begin b_ch = sch("LEVEL UP!!", 10, b_col - 5); b_rain = 1; end
                    if (s_row == 5'd10) begin
                        s_color = rainbow(s_col[2:0] + frame_cnt[3:1]);
                        case (banner_arg[2:0])
                            3'd1:    if (s_col >= 13 && s_col < 27) s_ch = sch("LV2 SHOP SHIRT", 14, s_col - 13);
                            default: if (s_col >= 14 && s_col < 26) s_ch = sch("LV3 GRADUATE", 12, s_col - 14);
                        endcase
                        // 2 players: say who levelled up ("P1" / "P2")
                        if (two_p && s_col == 6'd10) s_ch = 8'h50;
                        if (two_p && s_col == 6'd11) s_ch = digit({3'b0, banner_arg[3]} + 4'd1);
                    end
                    if (s_row == 5'd11 && s_col >= 12 && s_col < 28) begin
                        s_color = 12'hBBC;
                        case (banner_arg[2:0])
                            3'd1:    s_ch = sch("DAMAGE+ FULL HP ", 16, s_col - 12);
                            default: s_ch = sch("FIRE X2 MANA X2 ", 16, s_col - 12);
                        endcase
                    end
                end
                default: begin
                    if (b_row == 4'd4 && b_col >= 6 && b_col < 14) begin b_ch = sch("VICTORY!", 8, b_col - 6); b_rain = 1; end
                    if (s_row == 5'd10 && s_col >= 12 && s_col < 28) begin s_ch = sch("ENTER THE PORTAL", 16, s_col - 12); s_color = 12'hFC3; end
                end
                endcase
            end
            if (state == ST_PLAY && paused && !menu_on && b_row == 4'd6 && b_col >= 7 && b_col < 13) b_ch = sch("PAUSED", 6, b_col - 7);
            // ---- ESC pause menu (panel x 48-591 / controls page x 8-631, y 88-407, drawn in stage B) ----
            if (state == ST_PLAY && menu_on) begin
                s_ch = 0; b_ch = 0; b_odd = 0; b_color = 12'hFC3;
                if (!menu_page) begin
                    if (b_row == 4'd3 && b_col >= 7 && b_col < 13) b_ch = sch("PAUSED", 6, b_col - 7);
                    s_color = 12'h99A;
                    if (s_row == 5'd9  && s_col >= 17 && s_col < 23) s_ch = sch("RESUME", 6, s_col - 17);
                    if (s_row == 5'd11 && s_col >= 16 && s_col < 24) s_ch = sch("CONTROLS", 8, s_col - 16);
                    if (s_row == 5'd13 && s_col >= 16 && s_col < 25) s_ch = sch("MAIN MENU", 9, s_col - 16);
                    // the chosen line in yellow with arrows round it
                    if (s_row == {2'b0, menu_sel, 1'b1} + 5'd8) begin
                        s_color = 12'hFC3;
                        if (s_col == 6'd13 && frame_cnt[4]) s_ch = 8'h3E;          // >
                        if (s_col == 6'd26 && frame_cnt[4]) s_ch = 8'h3C;          // <
                    end
                    if (s_row == 5'd17 && s_col >= 6 && s_col < 34) begin s_ch = sch("UP DOWN: MOVE   FIRE: CHOOSE", 28, s_col - 6); s_color = 12'h778; end
                    if (s_row == 5'd19 && s_col >= 11 && s_col < 28) begin s_ch = sch("ESC: BACK TO GAME", 17, s_col - 11); s_color = 12'h778; end
                end else begin
                    if (b_row == 4'd3 && b_col >= 6 && b_col < 14) b_ch = sch("CONTROLS", 8, b_col - 6);
                    // the same table as the title screen (wide panel, x 8-631)
                    if (s_row == 5'd8) begin
                        if (s_col >= 6 && s_col < 13)  begin s_ch = sch("P1 KEYS", 7, s_col - 6);   s_color = 12'hF96; end
                        if (s_col >= 14 && s_col < 22) begin s_ch = sch("P1 BOARD", 8, s_col - 14); s_color = 12'hF96; end
                        if (s_col >= 25 && s_col < 27) begin s_ch = sch("P2", 2, s_col - 25);       s_color = 12'h7CF; end
                    end
                    if (s_row >= 5'd10 && s_row <= 5'd16 && !s_row[0]) begin
                        if (s_col >= 1 && s_col < 5) begin
                            s_color = 12'h99A;
                            case (s_row[2:1])
                                2'd1:    s_ch = sch("MOVE", 4, s_col - 1);
                                2'd2:    s_ch = sch("FIRE", 4, s_col - 1);
                                2'd3:    s_ch = sch("SWAP", 4, s_col - 1);
                                default: s_ch = sch("DASH", 4, s_col - 1);
                            endcase
                        end
                        if (s_col >= 6 && s_col < 13) begin
                            s_color = 12'hFCA;
                            case (s_row[2:1])
                                2'd1:    s_ch = sch("W A S D", 7, s_col - 6);
                                2'd2:    s_ch = sch("SPACE  ", 7, s_col - 6);
                                2'd3:    s_ch = sch("E      ", 7, s_col - 6);
                                default: s_ch = sch("L-SHIFT", 7, s_col - 6);
                            endcase
                        end
                        if (s_col >= 14 && s_col < 24) begin
                            s_color = 12'hFCA;
                            case (s_row[2:1])
                                2'd1:    s_ch = sch("BTNU/D/L/R", 10, s_col - 14);
                                2'd2:    s_ch = sch("BTNC      ", 10, s_col - 14);
                                2'd3:    s_ch = sch("SW14      ", 10, s_col - 14);
                                default: s_ch = sch("SW15      ", 10, s_col - 14);
                            endcase
                        end
                        if (s_col >= 25 && s_col < 39) begin
                            s_color = 12'hAEF;
                            case (s_row[2:1])
                                2'd1:    s_ch = sch("ARROWS        ", 14, s_col - 25);
                                2'd2:    s_ch = sch("NUM1 OR /     ", 14, s_col - 25);
                                2'd3:    s_ch = sch("NUM2 OR .     ", 14, s_col - 25);
                                default: s_ch = sch("NUM3 OR RSHIFT", 14, s_col - 25);
                            endcase
                        end
                    end
                    if (s_row == 5'd19) begin
                        if (s_col >= 1 && s_col < 14)  begin s_ch = sch("SW0 2 PLAYERS", 13, s_col - 1);  s_color = 12'h99A; end
                        if (s_col >= 15 && s_col < 27) begin s_ch = sch("SW1 AUTO-AIM", 12, s_col - 15); s_color = 12'h99A; end
                        if (s_col >= 29 && s_col < 38) begin s_ch = sch("ESC PAUSE", 9, s_col - 29);     s_color = 12'h99A; end
                    end
                    if (s_row == 5'd22 && s_col >= 11 && s_col < 28 && frame_cnt[5]) begin s_ch = sch("FIRE OR ESC: BACK", 17, s_col - 11); s_color = 12'h99A; end
                end
            end
            // ---- game over panel ----
            if (state == ST_OVER) begin
                if (b_row == 4'd4 && b_col >= 5 && b_col < 15) b_ch = sch("GAME OVER!", 10, b_col - 5);
                if (s_row == 5'd14 && s_col >= 15 && s_col < 21) s_ch = sch("FLOOR ", 6, s_col - 15);
                if (s_row == 5'd14 && s_col >= 21 && s_col < 24) begin
                    s_ch = (s_col == 21) ? digit(floor_n) : (s_col == 22) ? 8'h2D : digit({1'b0, room_idx}); s_color = 12'hFC3; end
                if (s_row == 5'd16 && s_col >= 15 && s_col < 21) s_ch = sch("SCORE ", 6, s_col - 15);
                if (s_row == 5'd16 && s_col >= 21 && s_col < 25) begin s_ch = digit(score[4*(24 - s_col) +: 4]); s_color = 12'hFC3; end
                if (s_row == 5'd18 && s_col >= 12 && s_col < 21) s_ch = sch("HI-SCORE ", 9, s_col - 12);
                if (s_row == 5'd18 && s_col >= 21 && s_col < 25) begin s_ch = digit(hiscore[4*(24 - s_col) +: 4]); s_color = 12'hFC3; end
                if (s_row == 5'd21 && s_col >= 10 && s_col < 30 && frame_cnt[5]) begin s_ch = sch("PRESS FIRE FOR TITLE", 20, s_col - 10); s_color = 12'h99A; end
            end
        end
        endcase
    end

    // ---------------- title screen decorations (use the character ports) ----------------
    reg       t1_hit, t2_hit; reg [6:0] t1_id, t2_id; reg [3:0] t1_row, t1_col, t2_row, t2_col; reg [2:0] t1_main, t2_main;
    reg       t1_face; reg [3:0] t1_fs; reg [3:0] t1_fpx;
    wire [9:0] t_fx = x - 10'd96;
    wire [3:0] tfpx;
    // parade: P1 at LV1, P2 at LV2, P1 at LV3 (each with that level's face)
    wire [2:0] t_fs = (t_fx[6:5] == 2'd1) ? 3'd4 : (t_fx[6:5] == 2'd2) ? 3'd7 : 3'd0;
    wire [9:0] t_fy = y - ((t_fs == 3'd4) ? 10'd149 : 10'd152);   // P2's LV2 face 3 px lower, as in the game
    face_rom u_face_t (.face({1'b0, t_fs}), .row(t_fy[4:0]), .col(t_fx[4:0]), .px(tfpx));
    // the Hydra under the title: its three photo heads at 24x24 (the 32x32 face picture
    // at 3/4) in a scaly ring, on the ends of the necks of the 2x body (x 288-351, y 216-279).
    // Worked out one pixel ahead (px1 / py1) and registered, like the in-game heads.
    //   centres: left (288, 222), middle (320, 208), right (352, 222); side heads bob with the body
    wire [9:0] tsb = frame_cnt[4] ? 10'd2 : 10'd0;
    wire [9:0] th_xc = px1 - 10'd320, th_yc = py1 - 10'd208;
    wire [9:0] th_xl = px1 - 10'd288, th_yl = py1 - 10'd222 - tsb;
    wire [9:0] th_xr = px1 - 10'd352, th_yr = py1 - 10'd222 - tsb;
    function [9:0] mag10(input [9:0] v); mag10 = v[9] ? -v : v; endfunction
    function th_in(input [9:0] dx, input [9:0] dy);          // inside the head's ring (r < 16)
        reg [9:0] ax, ay;
        begin ax = mag10(dx); ay = mag10(dy);
              th_in = (ax < 10'd16) && (ay < 10'd16) && (ax * ax + ay * ay < 10'd256); end
    endfunction
    wire thc = th_in(th_xc, th_yc), thl = th_in(th_xl, th_yl), thr = th_in(th_xr, th_yr);
    wire [9:0] th_x = thc ? th_xc : thl ? th_xl : th_xr;
    wire [9:0] th_y = thc ? th_yc : thl ? th_yl : th_yr;
    wire [9:0] th_ax = mag10(th_x), th_ay = mag10(th_y);
    wire [9:0] th_d2 = th_ax * th_ax + th_ay * th_ay;
    wire [9:0] th_fx = th_x + 10'd12, th_fy = th_y + 10'd12;            // 0..23 inside the face box
    wire [12:0] th_fxm = th_fx[4:0] * 8'd171, th_fym = th_fy[4:0] * 8'd171;   // x*171>>7 = x*4/3
    wire [3:0] th_fs = thc ? 4'd12 : thl ? 4'd10 : 4'd8;
    wire [3:0] th_fpx;
    face_rom u_face_th (.face(th_fs), .row(th_fym[11:7]), .col(th_fxm[11:7]), .px(th_fpx));
    reg       tq_face, tq_mane; reg [3:0] tq_fs, tq_px;
    always @(posedge clk) begin
        tq_face <= (thc || thl || thr) && th_fx < 10'd24 && th_fy < 10'd24 && th_fpx != 4'd0;
        tq_mane <= (thc || thl || thr);
        tq_fs   <= th_fs;
        tq_px   <= (th_fx < 10'd24 && th_fy < 10'd24 && th_fpx != 4'd0) ? th_fpx :
                   (th_d2 >= 10'd196) ? 4'd1 : (th_d2 >= 10'd144) ? 4'd2 : 4'd3;
    end
    reg       t2_face; reg [3:0] t2_fs, t2_fpx;
    reg [9:0] tdx, tdy, t1y;
    always @* begin
        t1_hit = 0; t2_hit = 0; t2_face = 0; t2_fs = 0; t2_fpx = 0; t1_id = 0; t2_id = 0; t1_row = 0; t1_col = 0; t2_row = 0; t2_col = 0; t1_main = 0; t2_main = 0;
        t1_face = 0; t1_fs = 0; t1_fpx = 0;
        tdx = x - 10'd96;
        t1y = y - 10'd152;
        if (y >= 10'd149 && y < 10'd200 && x >= 10'd96 && x < 10'd192) begin
            // the hero in his three outfits: face photo on top, chibi body below
            if (t_fy < 10'd32 && tfpx != 4'd0) begin
                t1_hit = 1; t1_face = 1; t1_fs = {1'b0, t_fs}; t1_fpx = tfpx;
            end else if (t1y >= 10'd32 && t1y < 10'd48) begin
                t1_hit = 1; t1_row = t1y[3:0]; t1_col = tdx[3:0];
                t1_id  = 6'd45 + {2'b0, tdx[6:5], 2'b0} + {4'b0, frame_cnt[4], 1'b0} + {5'b0, tdx[4]};
                t1_main = (tdx[6:5] == 2'd2) ? 3'd5 : {1'b0, tdx[6:5]};
            end
        end else if (y >= 10'd168 && y < 10'd200 && x >= 10'd96 && x < 10'd544) begin
            // a parade of 14 sprites at 2x: knights, enemies, chest and weapons
            t1_row = y[4:1] - 4'd4;          // (y - 168) / 2 ; 168 = 5*32 + 8
            t1_col = tdx[4:1];
            t1_hit = 1;
            case (tdx[8:5])      // the hero's three outfits, then the monsters and a chest
                4'd6: begin t1_id = 6'd2 + {5'd0, frame_cnt[4]};   t1_main = 3'd2; end
                4'd7: begin t1_id = 6'd4 + {5'd0, frame_cnt[4]};   t1_main = 3'd3; end
                4'd8: begin t1_id = 6'd8 + {5'd0, frame_cnt[2]};   t1_main = 3'd5; end
                4'd9: begin t1_id = 6'd6 + {5'd0, frame_cnt[4]};   t1_main = 3'd4; end
                4'd10: begin t1_id = 6'd41 + {5'd0, frame_cnt[4]}; t1_main = 3'd5; end
                4'd11: begin t1_id = 6'd12; t1_main = 3'd7; end
                4'd12: begin t1_id = 6'd19; t1_main = 3'd7; end
                4'd13: begin t1_id = 6'd15; t1_main = 3'd7; end
                default: t1_hit = 0;
            endcase
        end
        // the boss, big, under the title
        tdx = x - 10'd288;
        tdy = y - 10'd216;
        if (tq_mane) begin
            // a head: the photo, or the scaly ring round it (face palette 13)
            t2_hit = 1; t2_face = 1; t2_fs = tq_face ? tq_fs : 4'd13; t2_fpx = tq_px;
        end else if (y >= 10'd216 && y < 10'd280 && x >= 10'd288 && x < 10'd352) begin
            t2_hit = 1; t2_id = 6'd33 + {3'b0, frame_cnt[4], tdy[5], tdx[5]}; t2_main = 3'd6;
            t2_row = tdy[4:1]; t2_col = tdx[4:1];
        end
    end

    // =====================================================================
    // Stage A -> B registers
    // =====================================================================
    reg        a_active; reg [9:0] a_x, a_y; reg [1:0] a_state;
    reg [11:0] a_tile; reg a_shadow;
    reg        a_pic;
    reg        a_c1, a_c2; reg [6:0] a_c1id, a_c2id; reg [3:0] a_c1r, a_c1c, a_c2r, a_c2c; reg [3:0] a_c1m, a_c2m; reg a_c1f, a_c2f; reg a_c1g, a_c2g;
    reg        a_c1face, a_c2face; reg [3:0] a_c1fs, a_c2fs; reg [3:0] a_c1fpx, a_c2fpx;
    reg        a_w; reg [6:0] a_wid; reg [3:0] a_wr, a_wc;
    reg        a_it; reg [6:0] a_itid; reg [3:0] a_itr, a_itc; reg a_itdim;
    reg        a_glow; reg [11:0] a_glowc;
    reg        a_pb; reg [11:0] a_pbc; reg a_kb; reg [11:0] a_kbc;
    reg        a_fx; reg [11:0] a_fxc;
    reg        a_hud; reg [11:0] a_hudc;
    reg        a_hpb; reg [11:0] a_hpbc;
    reg [7:0]  a_sch; reg [11:0] a_scol; reg [2:0] a_srow, a_sbit; reg a_s_ok;
    reg [7:0]  a_bch; reg [11:0] a_bcol; reg [2:0] a_brow, a_bbit; reg a_brain;
    reg [3:0]  a_flash; reg a_dim; reg a_menu; reg a_mpage;

    always @(posedge clk) begin
        a_active <= active; a_x <= x; a_y <= y; a_state <= state;
        a_tile <= tile_c; a_shadow <= shadow && (state != ST_TITLE);
        a_pic <= pic_px;
        if (state == ST_TITLE) begin
            a_c1 <= t1_hit; a_c1id <= t1_id; a_c1r <= t1_row; a_c1c <= t1_col; a_c1m <= t1_main; a_c1f <= 0; a_c1g <= 0;
            a_c1face <= t1_face; a_c1fs <= t1_fs; a_c1fpx <= t1_fpx;
            a_c2face <= t2_face; a_c2fs <= t2_fs; a_c2fpx <= t2_fpx;
            a_c2 <= t2_hit; a_c2id <= t2_id; a_c2r <= t2_row; a_c2c <= t2_col; a_c2m <= t2_main; a_c2f <= 0; a_c2g <= 0;
            a_w <= 0; a_it <= 0; a_glow <= 0; a_pb <= 0; a_kb <= 0; a_fx <= 0;
        end else begin
            a_c1 <= c1_hit && y >= 10'd32; a_c1id <= c1_id; a_c1r <= c1_row; a_c1c <= c1_col; a_c1m <= c1_main; a_c1f <= c1_flash; a_c1g <= c1_grey;
            a_c1face <= c1_face; a_c1fs <= c1_fs; a_c1fpx <= c1_fpx;
            a_c2face <= c2_face; a_c2fs <= c2_fs; a_c2fpx <= c2_fpx;
            a_c2 <= c2_hit && y >= 10'd32; a_c2id <= c2_id; a_c2r <= c2_row; a_c2c <= c2_col; a_c2m <= c2_main; a_c2f <= c2_flash; a_c2g <= c2_grey;
            a_w <= w_hit && y >= 10'd32; a_wid <= w_id; a_wr <= w_row; a_wc <= w_col;
            a_it <= it_hit; a_itid <= it_id; a_itr <= it_row; a_itc <= it_col; a_itdim <= it_dim;
            a_glow <= glow && y >= 10'd32; a_glowc <= glow_c;
            a_pb <= pb_hit_a && y >= 10'd32; a_pbc <= pb_c_a; a_kb <= kb_hit_a && y >= 10'd32; a_kbc <= kb_c_a;
            a_fx <= fx_hit_a && y >= 10'd32; a_fxc <= fx_c_a;
        end
        a_hud <= hud && state != ST_TITLE; a_hudc <= hud_c;
        a_hpb <= hp_bar; a_hpbc <= hp_bar_c;
        a_sch <= s_ch; a_scol <= s_color; a_srow <= (state == ST_TITLE && y >= 10'd288) ? tl_gy : ys[3:1]; a_sbit <= 3'd7 - x[3:1]; a_s_ok <= (y >= 10'd8);
        a_bch <= b_ch; a_bcol <= b_color; a_brow <= y[4:2]; a_bbit <= 3'd7 - xb[4:2]; a_brain <= b_rain;
        a_flash <= flash_t;
        a_dim <= (state == ST_OVER) || (state == ST_PLAY && paused);
        a_menu <= (state == ST_PLAY) && menu_on; a_mpage <= menu_page;
    end

    // =====================================================================
    // STAGE B: ROM lookups and layer composition
    // =====================================================================
    wire [3:0] c1_spx, c2_spx, w_px, it_px;
    sprite_rom r_c1 (.id(a_c1id), .row(a_c1r), .col(a_c1c), .px(c1_spx));
    sprite_rom r_c2 (.id(a_c2id), .row(a_c2r), .col(a_c2c), .px(c2_spx));
    sprite_rom r_w  (.id(a_wid),  .row(a_wr),  .col(a_wc),  .px(w_px));
    sprite_rom r_it (.id(a_itid), .row(a_itr), .col(a_itc), .px(it_px));
    // a character pixel is either a sprite pixel or a face-photo pixel
    wire [3:0] c1_px = a_c1face ? a_c1fpx : c1_spx;
    wire [3:0] c2_px = a_c2face ? a_c2fpx : c2_spx;
    wire [11:0] c1_frgb, c2_frgb;
    face_palette fp_c1 (.face(a_c1fs), .idx(a_c1fpx), .rgb(c1_frgb));
    face_palette fp_c2 (.face(a_c2fs), .idx(a_c2fpx), .rgb(c2_frgb));
    wire [11:0] c1_rgb, c2_rgb, w_rgb, it_rgb;
    wire [11:0] c1_srgb, c2_srgb;
    palette p_c1 (.idx(c1_spx), .main_sel(a_c1m), .rgb(c1_srgb));
    assign c1_rgb = a_c1face ? c1_frgb : c1_srgb;
    palette p_c2 (.idx(c2_spx), .main_sel(a_c2m), .rgb(c2_srgb));
    assign c2_rgb = a_c2face ? c2_frgb : c2_srgb;
    palette p_w  (.idx(w_px),  .main_sel(3'd7),  .rgb(w_rgb));
    palette p_it (.idx(it_px), .main_sel(3'd7),  .rgb(it_rgb));

    wire [7:0] s_bits, b_bits, b_bits_up;
    font_rom f_s  (.ch(a_sch), .row(a_srow),        .bits(s_bits));
    font_rom f_b  (.ch(a_bch), .row(a_brow),        .bits(b_bits));
    font_rom f_bs (.ch(a_bch), .row(a_brow - 3'd1), .bits(b_bits_up));
    wire s_on  = a_s_ok && a_sch != 0 && s_bits[a_sbit];
    wire b_on  = a_bch != 0 && b_bits[a_bbit];
    // shadow of big text: pixel one font-pixel up-left is lit
    wire b_sh  = a_bch != 0 && a_brow != 0 && a_bbit != 3'd7 && b_bits_up[a_bbit + 3'd1];

    reg [11:0] c;
    always @* begin
        if (a_state == ST_TITLE)
            c = (a_x[4] ^ a_y[4]) ? 12'h112 : 12'h001;
        else
            c = a_shadow ? halfc(a_pic ? bg_rgb : a_tile) : (a_pic ? bg_rgb : a_tile);
        if (a_state == ST_TITLE && (((a_y >= 10'd56 && a_y < 10'd60) || (a_y >= 10'd140 && a_y < 10'd144)) && a_x >= 10'd64 && a_x < 10'd576))
            c = 12'hFC3;
        if (a_glow) c = a_glowc;
        if (a_it && it_px != 0) c = a_itdim ? halfc(it_rgb) : it_rgb;
        if (a_c2 && c2_px != 0) c = a_c2f ? 12'hFFF : a_c2g ? greyc(c2_rgb) : c2_rgb;
        if (a_c1 && c1_px != 0) c = a_c1f ? 12'hFFF : a_c1g ? greyc(c1_rgb) : c1_rgb;
        if (a_w && w_px != 0)   c = w_rgb;
        if (a_pb) c = a_pbc;
        if (a_kb) c = a_kbc;
        if (a_fx) c = a_fxc;
        if (a_dim) c = halfc(c);
        if (a_hud) begin
            c = a_hudc;
            if (a_it && it_px != 0) c = it_rgb;          // weapon icon
        end
        if (a_hpb) c = a_hpbc;
        if (a_state == ST_OVER && a_y >= 10'd112 && a_y < 10'd368 && a_x >= 10'd128 && a_x < 10'd512)
            c = (a_y < 10'd116 || a_y >= 10'd364 || a_x < 10'd132 || a_x >= 10'd508) ? 12'hFC3 : 12'h102;
        // menu panel x 48-591; the controls page is wider (x 8-631) for the 3-column table
        if (a_menu && a_y >= 10'd88 && a_y < 10'd408 && a_x >= (a_mpage ? 10'd8 : 10'd48) && a_x < (a_mpage ? 10'd632 : 10'd592))
            c = (a_y < 10'd92 || a_y >= 10'd404 || a_x < (a_mpage ? 10'd12 : 10'd52) || a_x >= (a_mpage ? 10'd628 : 10'd588)) ? 12'hFC3 : 12'h102;
        if (s_on) c = a_scol;
        if (b_sh && !b_on) c = 12'h000;
        if (b_on) c = a_brain ? rainbow(a_x[7:5] + a_y[6:4] + frame_cnt[3:1]) : a_bcol;
        if (a_flash != 0) c = brighten(c, a_flash);
        if (!a_active) c = 12'h000;
    end

    always @(posedge clk) rgb <= c;
endmodule
