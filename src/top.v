// top: Silicon Knight -- a 1-2 player dungeon shooter for the Nexys A7-100T.
//
//   clk_gen -> 25 MHz pixel clock for everything
//   buttons -> debouncer -+
//                         +-> input_mux -> game_core -> vga_renderer -> VGA
//   pads    -> ps2_controller             |          -> seg7_driver  -> 7-segment
//                                         |          -> led_ctrl     -> LEDs
//                                         +--------- -> audio_pwm    -> audio jack
module top #(
    parameter integer DEBOUNCE_CYCLES = 250_000,   // 10 ms
    parameter integer PS2_POLL_CYCLES = 400_000    // 16 ms
) (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,
    input  wire        BTNC, BTNU, BTND, BTNL, BTNR,
    input  wire [15:0] SW,
    output wire [15:0] LED,
    output wire        LED16_R, LED16_G, LED16_B,
    output wire        CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0]  AN,
    output reg  [3:0]  VGA_R, VGA_G, VGA_B,
    output reg         VGA_HS, VGA_VS,
    output wire        AUD_PWM, AUD_SD,
    // PS2 gamepad A on Pmod JA (pins 1-4), gamepad B on Pmod JB (pins 1-4)
    output wire        JA_ATT, JA_CMD, JA_CLK,
    input  wire        JA_DAT,
    output wire        JB_ATT, JB_CMD, JB_CLK,
    input  wire        JB_DAT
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
    reg [1:0] sw0_s, sw1_s, sw15_s;
    always @(posedge clk) begin
        sw0_s <= {sw0_s[0], SW[0]};
        sw1_s <= {sw1_s[0], SW[1]};
        sw15_s <= {sw15_s[0], SW[15]};
    end
    wire sw0 = sw0_s[1], sw1 = sw1_s[1], sw15 = sw15_s[1];

    wire [5:0] pad_a, pad_b;
    wire       pad_a_start, pad_b_start, pad_a_ok, pad_b_ok;
    ps2_controller #(.POLL_CYCLES(PS2_POLL_CYCLES)) pad_ctl_a (
        .clk(clk), .rst(rst), .att(JA_ATT), .cmd(JA_CMD), .sclk(JA_CLK), .dat(JA_DAT),
        .ctrl(pad_a), .start(pad_a_start), .connected(pad_a_ok));
    ps2_controller #(.POLL_CYCLES(PS2_POLL_CYCLES)) pad_ctl_b (
        .clk(clk), .rst(rst), .att(JB_ATT), .cmd(JB_CMD), .sclk(JB_CLK), .dat(JB_DAT),
        .ctrl(pad_b), .start(pad_b_start), .connected(pad_b_ok));

    wire [5:0] p1_cmd, p2_cmd;
    wire       start;
    input_mux u_mux (
        .two_player(sw0),
        .btn_u(bu), .btn_d(bd), .btn_l(bl), .btn_r(br), .btn_c(bc),
        .pad_a(pad_a), .pad_b(pad_b), .pad_a_start(pad_a_start), .pad_b_start(pad_b_start),
        .p1_cmd(p1_cmd), .p2_cmd(p2_cmd), .start(start));

    // ---------------- VGA timing & randomness ----------------
    wire [9:0] vx, vy;
    wire       vactive, hs, vs, frame_tick;
    vga_sync u_sync (.clk(clk), .rst(rst), .x(vx), .y(vy), .active(vactive),
                     .hsync(hs), .vsync(vs), .frame_tick(frame_tick));

    wire [15:0] rnd;
    lfsr u_lfsr (.clk(clk), .rst(rst), .q(rnd));

    // ---------------- game core ----------------
    wire [1:0]   state;
    wire         two_p, door_open, room_clear;
    wire [2:0]   room_tpl;
    wire [7:0]   banner, frame_cnt;
    wire [15:0]  score, hiscore, room_bcd;
    wire [19:0]  p_x, p_y;
    wire [1:0]   p_alive, p_left, p_blink;
    wire [5:0]   p_hp;
    wire [79:0]  e_x, e_y, k_x, k_y;
    wire [7:0]   e_alive, e_flash, k_alive;
    wire [15:0]  e_type, b_alive, b_own;
    wire [159:0] b_x, b_y;
    wire ev_start, ev_shoot, ev_hit, ev_kill, ev_hurt, ev_clear, ev_over;

    game_core u_game (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .p1_cmd(p1_cmd), .p2_cmd(p2_cmd), .start_btn(start),
        .two_player_sw(sw0), .auto_aim(sw1), .pause(sw15), .rnd(rnd),
        .state(state), .two_p(two_p), .room_tpl(room_tpl), .door_open(door_open),
        .room_clear(room_clear), .banner(banner), .score(score), .hiscore(hiscore),
        .room_bcd(room_bcd), .frame_cnt(frame_cnt),
        .p_x_flat(p_x), .p_y_flat(p_y), .p_alive_flat(p_alive), .p_hp_flat(p_hp),
        .p_left_flat(p_left), .p_blink_flat(p_blink),
        .e_x_flat(e_x), .e_y_flat(e_y), .e_alive_flat(e_alive), .e_type_flat(e_type),
        .e_flash_flat(e_flash),
        .b_x_flat(b_x), .b_y_flat(b_y), .b_alive_flat(b_alive), .b_own_flat(b_own),
        .k_x_flat(k_x), .k_y_flat(k_y), .k_alive_flat(k_alive),
        .ev_start(ev_start), .ev_shoot(ev_shoot), .ev_hit(ev_hit), .ev_kill(ev_kill),
        .ev_hurt(ev_hurt), .ev_clear(ev_clear), .ev_over(ev_over));

    // ---------------- video ----------------
    wire [11:0] rgb;
    vga_renderer u_render (
        .clk(clk), .x(vx), .y(vy), .active(vactive),
        .state(state), .two_p(two_p), .room_tpl(room_tpl), .door_open(door_open),
        .room_clear(room_clear), .banner(banner), .score(score), .hiscore(hiscore),
        .room_bcd(room_bcd), .frame_cnt(frame_cnt), .paused(sw15), .auto_aim(sw1),
        .p_x_flat(p_x), .p_y_flat(p_y), .p_alive_flat(p_alive), .p_hp_flat(p_hp),
        .p_left_flat(p_left), .p_blink_flat(p_blink),
        .e_x_flat(e_x), .e_y_flat(e_y), .e_alive_flat(e_alive), .e_type_flat(e_type),
        .e_flash_flat(e_flash),
        .b_x_flat(b_x), .b_y_flat(b_y), .b_alive_flat(b_alive), .b_own_flat(b_own),
        .k_x_flat(k_x), .k_y_flat(k_y), .k_alive_flat(k_alive),
        .rgb(rgb));

    // The colour passes through two registers (renderer + output register),
    // so the sync pulses are delayed by two clocks to stay lined up.
    reg hs_d, vs_d;
    always @(posedge clk) begin
        hs_d   <= hs;   vs_d   <= vs;
        VGA_HS <= hs_d; VGA_VS <= vs_d;
        {VGA_R, VGA_G, VGA_B} <= rgb;
    end

    // ---------------- 7-segment, LEDs, sound ----------------
    wire [6:0] seg;
    seg7_driver u_seg (.clk(clk), .rst(rst), .digits({score, room_bcd}),
                       .seg(seg), .dp(DP), .an(AN));
    assign {CG, CF, CE, CD, CC, CB, CA} = seg;

    led_ctrl u_led (.clk(clk), .state(state), .room_clear(room_clear),
                    .sw0(sw0), .sw1(sw1), .sw15(sw15), .two_p(two_p),
                    .hp1(p_hp[2:0]), .hp2(p_hp[5:3]),
                    .led(LED), .led16_r(LED16_R), .led16_g(LED16_G), .led16_b(LED16_B));

    audio_pwm u_audio (.clk(clk), .rst(rst),
                       .ev_start(ev_start), .ev_shoot(ev_shoot), .ev_hit(ev_hit),
                       .ev_kill(ev_kill), .ev_hurt(ev_hurt), .ev_clear(ev_clear),
                       .ev_over(ev_over), .aud_pwm(AUD_PWM), .aud_sd(AUD_SD));
endmodule
