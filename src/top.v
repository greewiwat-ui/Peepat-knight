// top: Peepat Knight -- a 1-2 player dungeon shooter for the Nexys A7-100T.
//
//   clk_gen -> 25 MHz pixel clock for everything
//   buttons -> debouncer -+
//                         +-> input_mux -> game_core -> vga_renderer -> VGA
//   keyboard-> ps2_keyboard               |          -> seg7_driver  -> 7-segment
//                                         |          -> led_ctrl     -> LEDs
//                                         +--------- -> audio_pwm    -> audio jack
module top #(
    parameter integer DEBOUNCE_CYCLES = 250_000    // 10 ms
) (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,
    input  wire        BTNC, BTNU, BTND, BTNL, BTNR,
    input  wire [15:0] SW,
    output wire [15:0] LED,
    output wire        LED16_R, LED16_G, LED16_B,
    output wire        LED17_R, LED17_G, LED17_B,
    output wire        CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0]  AN,
    output reg  [3:0]  VGA_R, VGA_G, VGA_B,
    output reg         VGA_HS, VGA_VS,
    output wire        AUD_PWM, AUD_SD,
    // USB keyboard on the "USB HOST" port, seen by the FPGA as PS/2
    input  wire        PS2_CLK, PS2_DATA
);
    // ---------------- clock & reset ----------------
    wire clk, rst;
    clk_gen u_clk (.clk100(CLK100MHZ), .rst_n_in(CPU_RESETN), .clk(clk), .rst(rst));

    // ---------------- inputs ----------------
    wire bu, bd, bl, br, bc;
    debouncer #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db_u (.clk(clk), .rst(rst), .din(BTNU), .dout(bu));
    debouncer #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db_d (.clk(clk), .rst(rst), .din(BTND), .dout(bd));
    debouncer #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db_l (.clk(clk), .rst(rst), .din(BTNL), .dout(bl));
    debouncer #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db_r (.clk(clk), .rst(rst), .din(BTNR), .dout(br));
    debouncer #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db_c (.clk(clk), .rst(rst), .din(BTNC), .dout(bc));

    // switches are synchronised to the clock
    reg [1:0] sw0_s, sw1_s, sw2_s, sw14_s, sw15_s;
    always @(posedge clk) begin
        sw0_s  <= {sw0_s[0],  SW[0]};
        sw1_s  <= {sw1_s[0],  SW[1]};
        sw2_s  <= {sw2_s[0],  SW[2]};
        sw14_s <= {sw14_s[0], SW[14]};
        sw15_s <= {sw15_s[0], SW[15]};
    end
    wire sw0 = sw0_s[1], sw1 = sw1_s[1], sw2 = sw2_s[1], sw14 = sw14_s[1], sw15 = sw15_s[1];

    wire [6:0] kb_p1, kb_p2;
    wire       kb_seen, kb_esc;
    ps2_keyboard u_kbd (
        .clk(clk), .rst(rst), .ps2_clk(PS2_CLK), .ps2_data(PS2_DATA),
        .p1_cmd(kb_p1), .p2_cmd(kb_p2), .esc(kb_esc), .seen(kb_seen));

    wire [6:0] p1_cmd, p2_cmd;
    wire       start;
    input_mux u_mux (
        .clk(clk), .sw_swap(sw14), .sw_dash(sw15),   // SW14 swap, SW15 dash (far from SW0 / SW1)
        .btn_u(bu), .btn_d(bd), .btn_l(bl), .btn_r(br), .btn_c(bc),
        .kb_p1(kb_p1), .kb_p2(kb_p2),
        .p1_cmd(p1_cmd), .p2_cmd(p2_cmd), .start(start));

    // ---------------- VGA timing & randomness ----------------
    wire [9:0] vx, vy;
    wire       vactive, hs, vs, frame_tick;
    vga_sync u_sync (.clk(clk), .rst(rst), .x(vx), .y(vy), .active(vactive),
                     .hsync(hs), .vsync(vs), .frame_tick(frame_tick));

    wire [15:0] rnd;
    lfsr u_lfsr (.clk(clk), .rst(rst), .q(rnd));

    // ---------------- pause menu (ESC) ----------------
    wire       menu_on, menu_page, menu_quit;
    wire [1:0] menu_sel;
    wire [1:0] state;
    pause_menu u_menu (
        .clk(clk), .rst(rst), .frame_tick(frame_tick), .playing(state == 2'd1),
        .esc(kb_esc),
        .up(bu | kb_p1[0] | kb_p2[0]), .down(bd | kb_p1[1] | kb_p2[1]), .ok(start),
        .on(menu_on), .sel(menu_sel), .page(menu_page), .quit(menu_quit));
    wire game_pause = sw2 | menu_on | menu_quit;          // SW2 or the ESC menu

    // ---------------- game core ----------------
    wire [1:0]   room_type;
    wire         two_p, room_clear;
    wire [3:0]   floor_n, flash_t, shake_t;
    wire [2:0]   room_idx, room_tpl;
    wire [3:0]   room_pic;
    wire [15:0]  team_exp;      // {P2 EXP, P1 EXP}
    wire [3:0]   banner_kind;
    wire [7:0]   door_state, door_dest, banner_t, frame_cnt;
    wire [4:0]   banner_arg;
    wire [15:0]  score, hiscore;
    wire [19:0]  p_x, p_y;
    wire [1:0]   p_alive, p_left, p_move, p_blink, p_muz;
    wire [5:0]   p_hp, p_sh, p_wpn, p_wpn2, p_form;
    wire [1:0]   p_tr;
    wire [1:0]   p_down;
    wire [13:0]  p_rev;
    wire [15:0]  p_en;
    wire [7:0]   p_dir;
    wire [3:0]   p_wlv;
    wire [79:0]  e_x, e_y;
    wire [7:0]   e_alive, e_flash, e_summon, e_left;
    wire [31:0]  e_type;      // 4 bits per enemy
    wire [15:0]  e_aux;       // 2 bits per enemy (7-seg digit, transistor ON)
    wire [9:0]   boss_x, boss_y;
    wire         boss_alive, boss_flash;
    wire [7:0]   boss_hp, boss_maxhp;
    wire [239:0] b_x, b_y;
    wire [23:0]  b_alive;
    wire [71:0]  b_kind;
    wire [319:0] k_x, k_y;
    wire [31:0]  k_alive, k_big;
    wire [95:0]  k_pz;        // enemy bullet looks (orb / pizza slice / whole pizza / rock / void orb)
    wire         gw_on;  wire [9:0] gw_x, gw_y;          // Pelt's well
    wire [3:0]   gc_on, gc_soon; wire [39:0] gc_x, gc_y;  // and crush marks
    wire [1:0]   boss_kind;
    wire [159:0] f_x, f_y;
    wire [15:0]  f_alive;
    wire [31:0]  f_kind;
    wire [79:0]  f_life;
    wire [63:0]  f_col;
    wire [79:0]  i_x, i_y;
    wire [7:0]   i_alive;
    wire [23:0]  i_type;
    wire [39:0]  i_data;
    wire ev_start, ev_shoot, ev_hit, ev_kill, ev_hurt, ev_clear, ev_over, ev_power, ev_boom, ev_open;

    game_core u_game (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .p1_cmd(p1_cmd), .p2_cmd(p2_cmd), .start_btn(start),
        .two_player_sw(sw0), .auto_aim(sw1), .pause(game_pause), .quit(menu_quit), .rnd(rnd),
        .state(state), .two_p(two_p), .floor_n(floor_n), .room_idx(room_idx), .room_type(room_type),
        .room_tpl(room_tpl), .room_pic(room_pic), .door_state(door_state), .door_dest(door_dest), .room_clear(room_clear),
        .banner_t(banner_t), .banner_kind(banner_kind), .banner_arg(banner_arg),
        .flash_t(flash_t), .shake_t(shake_t), .score(score), .hiscore(hiscore), .frame_cnt(frame_cnt),
        .p_x_flat(p_x), .p_y_flat(p_y), .p_alive_flat(p_alive), .p_hp_flat(p_hp), .p_sh_flat(p_sh),
        .p_en_flat(p_en), .p_dir_flat(p_dir), .p_left_flat(p_left), .p_move_flat(p_move),
        .p_blink_flat(p_blink), .p_wpn_flat(p_wpn), .p_wlv_flat(p_wlv), .p_wpn2_flat(p_wpn2), .p_muz_flat(p_muz),
        .p_form_flat(p_form), .exp_out(team_exp), .p_tr_flat(p_tr), .p_down_flat(p_down), .p_rev_flat(p_rev),
        .e_x_flat(e_x), .e_y_flat(e_y), .e_alive_flat(e_alive), .e_type_flat(e_type), .e_aux_flat(e_aux),
        .e_flash_flat(e_flash), .e_summon_flat(e_summon), .e_left_flat(e_left),
        .boss_x(boss_x), .boss_y(boss_y), .boss_alive(boss_alive), .boss_hp(boss_hp),
        .boss_maxhp(boss_maxhp), .boss_flash(boss_flash), .boss_kind(boss_kind),
        .b_x_flat(b_x), .b_y_flat(b_y), .b_alive_flat(b_alive), .b_kind_flat(b_kind),
        .k_x_flat(k_x), .k_y_flat(k_y), .k_alive_flat(k_alive), .k_big_flat(k_big), .k_pz_flat(k_pz), .gw_on(gw_on), .gw_x(gw_x), .gw_y(gw_y), .gc_on(gc_on), .gc_soon(gc_soon), .gc_x_flat(gc_x), .gc_y_flat(gc_y),
        .f_x_flat(f_x), .f_y_flat(f_y), .f_alive_flat(f_alive), .f_kind_flat(f_kind),
        .f_life_flat(f_life), .f_col_flat(f_col),
        .i_x_flat(i_x), .i_y_flat(i_y), .i_alive_flat(i_alive), .i_type_flat(i_type), .i_data_flat(i_data),
        .ev_start(ev_start), .ev_shoot(ev_shoot), .ev_hit(ev_hit), .ev_kill(ev_kill), .ev_hurt(ev_hurt),
        .ev_clear(ev_clear), .ev_over(ev_over), .ev_power(ev_power), .ev_boom(ev_boom), .ev_open(ev_open));

    // ---------------- video ----------------
    wire [11:0] rgb;
    vga_renderer u_render (
        .clk(clk), .x(vx), .y(vy), .active(vactive),
        .state(state), .two_p(two_p), .floor_n(floor_n), .room_idx(room_idx), .room_type(room_type),
        .room_tpl(room_tpl), .room_pic(room_pic), .door_state(door_state), .door_dest(door_dest), .room_clear(room_clear),
        .banner_t(banner_t), .banner_kind(banner_kind), .banner_arg(banner_arg),
        .flash_t(flash_t), .shake_t(shake_t), .score(score), .hiscore(hiscore), .frame_cnt(frame_cnt),
        .paused(game_pause), .auto_aim(sw1),
        .menu_on(menu_on), .menu_sel(menu_sel), .menu_page(menu_page),
        .p_x_flat(p_x), .p_y_flat(p_y), .p_alive_flat(p_alive), .p_hp_flat(p_hp), .p_sh_flat(p_sh),
        .p_en_flat(p_en), .p_dir_flat(p_dir), .p_left_flat(p_left), .p_move_flat(p_move),
        .p_blink_flat(p_blink), .p_wpn_flat(p_wpn), .p_wlv_flat(p_wlv), .p_wpn2_flat(p_wpn2), .p_muz_flat(p_muz),
        .p_form_flat(p_form), .exp_in(team_exp), .p_tr_flat(p_tr), .p_down_flat(p_down), .p_rev_flat(p_rev),
        .e_x_flat(e_x), .e_y_flat(e_y), .e_alive_flat(e_alive), .e_type_flat(e_type), .e_aux_flat(e_aux),
        .e_flash_flat(e_flash), .e_summon_flat(e_summon), .e_left_flat(e_left),
        .boss_x(boss_x), .boss_y(boss_y), .boss_alive(boss_alive), .boss_hp(boss_hp),
        .boss_maxhp(boss_maxhp), .boss_flash(boss_flash), .boss_kind(boss_kind),
        .b_x_flat(b_x), .b_y_flat(b_y), .b_alive_flat(b_alive), .b_kind_flat(b_kind),
        .k_x_flat(k_x), .k_y_flat(k_y), .k_alive_flat(k_alive), .k_big_flat(k_big), .k_pz_flat(k_pz), .gw_on(gw_on), .gw_x(gw_x), .gw_y(gw_y), .gc_on(gc_on), .gc_soon(gc_soon), .gc_x_flat(gc_x), .gc_y_flat(gc_y),
        .f_x_flat(f_x), .f_y_flat(f_y), .f_alive_flat(f_alive), .f_kind_flat(f_kind),
        .f_life_flat(f_life), .f_col_flat(f_col),
        .i_x_flat(i_x), .i_y_flat(i_y), .i_alive_flat(i_alive), .i_type_flat(i_type), .i_data_flat(i_data),
        .rgb(rgb));

    // The colour passes through three registers (two renderer stages + output
    // register), so the sync pulses are delayed by three clocks to stay lined up.
    reg [2:0] hs_d, vs_d;
    always @(posedge clk) begin
        hs_d <= {hs_d[1:0], hs};
        vs_d <= {vs_d[1:0], vs};
        VGA_HS <= hs_d[1];
        VGA_VS <= vs_d[1];
        {VGA_R, VGA_G, VGA_B} <= rgb;
    end

    // ---------------- 7-segment, LEDs, sound ----------------
    // left 4 digits: score, right: floor - room  (e.g. "0128 1-3" shows as 0128 01 03)
    wire [6:0] seg;
    seg7_driver u_seg (.clk(clk), .rst(rst), .digits({score, 4'h0, floor_n, 4'h0, 1'b0, room_idx}),
                       .seg(seg), .dp(DP), .an(AN));
    assign {CG, CF, CE, CD, CC, CB, CA} = seg;

    led_ctrl u_led (.clk(clk), .state(state), .room_clear(room_clear),
                    .sw0(sw0), .sw1(sw1), .sw2(sw2), .sw15(sw15),
                    .hp1(p_hp[2:0]), .en1(p_en[7:0]), .flash(flash_t),
                    .led(LED), .led16_r(LED16_R), .led16_g(LED16_G), .led16_b(LED16_B),
                    .led17_r(LED17_R), .led17_g(LED17_G), .led17_b(LED17_B));

    audio_pwm u_audio (.clk(clk), .rst(rst),
                       .ev_start(ev_start), .ev_shoot(ev_shoot), .ev_hit(ev_hit),
                       .ev_kill(ev_kill), .ev_hurt(ev_hurt), .ev_clear(ev_clear), .ev_over(ev_over),
                       .ev_power(ev_power), .ev_boom(ev_boom), .ev_open(ev_open),
                       .aud_pwm(AUD_PWM), .aud_sd(AUD_SD));
endmodule
