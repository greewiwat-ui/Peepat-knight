// game_core: all game state and rules of Peepat Knight.
//
// Timing idea: the renderer reads the game state while the screen is drawn,
// and the game core only changes the state during vertical blanking.
// On every frame_tick (start of vblank, 60 Hz) a sequencer walks through every
// object one at a time, a few clock cycles each:
//
//   PH_SPAWN  -> summon new enemies at random free spots (start of a wave)
//   PH_PLAYER -> move the knights, swap / fire weapons, energy & shield regen,
//                transformations (the form follows the weapon in hand)
//   PH_PBUL   -> move the 24 player bullets, hit walls / enemies / boss,
//                fireball explosions (area damage)
//   PH_ENEMY  -> move the 8 enemies (chase, wall-following, bats, eyes), attacks
//   PH_BOSS   -> the hydra boss: movement and three bullet patterns
//   PH_EBUL   -> move the 32 enemy bullets, hit walls / players
//   PH_ITEM   -> energy orbs (magnet), hearts, chests, weapons, shrine, portal
//   PH_FX     -> move the 16 particles, then turn queued "bursts" into particles
//   PH_ROOM   -> waves, room cleared, doors, next room, next floor, game over
//
// The whole update takes a few thousand cycles; vblank is 36,000 cycles.
//
// Movement uses one shared "wall checker": the sequencer loads a candidate
// position into (cx, cy) and on the next cycle four room_map lookups tell
// whether any corner of the hitbox would be inside a wall, crate or locked door.
//
// Sizes: knights / enemies 32x32 px (24x24 hitbox), boss 64x64 (48x48 hitbox),
// bullets 8x8 (12x12 for laser / fireball / boss orbs). Bullets keep their
// position in quarter pixels so that 16 shooting directions look smooth.
module game_core (
    input  wire        clk,
    input  wire        rst,
    input  wire        frame_tick,
    input  wire [6:0]  p1_cmd,        // {swap, dash, fire, right, left, down, up}
    input  wire [6:0]  p2_cmd,
    input  wire        start_btn,
    input  wire        two_player_sw, // SW0, latched when a game starts
    input  wire        auto_aim,      // SW1
    input  wire        pause,         // SW2 or the pause menu
    input  wire        quit,          // pause menu: back to the title screen
    input  wire [15:0] rnd,

    // ---- general state ----
    output reg  [1:0]  state,         // 0 title, 1 play, 2 game over
    output reg         two_p,
    output reg  [3:0]  floor_n,       // 1..9
    output reg  [2:0]  room_idx,      // 1..5 (5 = boss)
    output reg  [1:0]  room_type,     // 0 battle, 1 treasure, 2 shrine, 3 boss
    output reg  [2:0]  room_tpl,
    output wire [3:0]  room_pic,      // picture: 1 CPE department hall, 2 lecture hall, 3 1119 Digital Classroom, 4 Common Room, 5 boss arena, 6 field in front of S14, 7 1114 Exploration Room, 8 computer lab
    output reg  [7:0]  door_state,    // 2 bits per side N,E,S,W: 0 sealed 1 locked 2 open
    output reg  [7:0]  door_dest,     // 2 bits per side: room type behind the door
    output reg         room_clear,
    output reg  [7:0]  banner_t,
    output reg  [3:0]  banner_kind,   // 1 room no. 2 boss 3 treasure 4 shrine 5 weapon 6 clear 7 portal 8 transform
    output reg  [4:0]  banner_arg,
    output reg  [3:0]  flash_t,       // white screen flash
    output reg  [3:0]  shake_t,       // screen shake
    output reg  [15:0] score,         // 4-digit BCD
    output reg  [15:0] hiscore,
    output reg  [7:0]  frame_cnt,

    // ---- knights ----
    output wire [19:0] p_x_flat, p_y_flat,
    output wire [1:0]  p_alive_flat,
    output wire [5:0]  p_hp_flat,      // 2 x 3 bits (0..6)
    output wire [5:0]  p_sh_flat,      // 2 x 3 bits shield (0..4)
    output wire [15:0] p_en_flat,      // 2 x 8 bits energy (0..200)
    output wire [7:0]  p_dir_flat,     // 2 x 4 bits aim direction (16 directions)
    output wire [1:0]  p_left_flat,
    output wire [1:0]  p_move_flat,
    output wire [1:0]  p_blink_flat,
    output wire [5:0]  p_wpn_flat,     // weapon in hand (2 x 3 bits)
    output wire [3:0]  p_wlv_flat,     // its level 0..2 (2 x 2 bits)
    output wire [5:0]  p_wpn2_flat,    // the other weapon slot
    output wire [1:0]  p_muz_flat,     // muzzle flash
    output wire [5:0]  p_form_flat,    // 2 x 3 bits: outfit 0 student, 1 shop jacket, 2 graduation gown
    output wire [15:0] exp_out,        // {P2 EXP, P1 EXP} (0..255 each)
    output wire [1:0]  p_tr_flat,      // transforming right now
    output wire [1:0]  p_down_flat,    // fallen (2-player): lying there, waiting for the partner
    output wire [13:0] p_rev_flat,     // revive progress, 0..119 frames, 7 bits per player
    // ---- enemies ----
    output wire [79:0] e_x_flat, e_y_flat,
    output wire [7:0]  e_alive_flat,
    output wire [31:0] e_type_flat,     // 4 bits per enemy
    output wire [15:0] e_aux_flat,      // 2 bits per enemy: 7-seg digit (0='3' 1='2' 2='1'), transistor ON
    output wire [7:0]  e_flash_flat,
    output wire [7:0]  e_summon_flat,  // still appearing from the summoning circle
    output wire [7:0]  e_left_flat,
    // ---- boss ----
    output wire [9:0]  boss_x, boss_y,
    output wire        boss_alive,
    output wire [7:0]  boss_hp, boss_maxhp,
    output wire        boss_flash,
    output wire [1:0]  boss_kind,       // 0 The CPE Hydra, 1 The Ping, 2 Pelt
    // ---- player bullets ----
    output wire [239:0] b_x_flat, b_y_flat,   // 24 x 10 bits (pixels)
    output wire [23:0]  b_alive_flat,
    output wire [71:0]  b_kind_flat,          // 24 x 3 bits = weapon id
    // ---- enemy bullets ----
    output wire [319:0] k_x_flat, k_y_flat,   // 32 x 10 bits
    output wire [31:0]  k_alive_flat,
    output wire [31:0]  k_big_flat,
    output wire [95:0]  k_pz_flat,       // 3 bits per enemy bullet: 0 orb, 1 pizza slice, 2 whole pizza, 3 rock, 4 void orb
    // Pelt: the gravity well (black hole) and up to 4 gravity-crush marks
    output wire         gw_on,
    output wire [9:0]   gw_x, gw_y,          // centre of the well
    output wire [3:0]   gc_on, gc_soon,      // crush marks: shown / about to slam
    output wire [39:0]  gc_x_flat, gc_y_flat,// mark centres
    // ---- particles ----
    output wire [159:0] f_x_flat, f_y_flat,   // 16 x 10 bits
    output wire [15:0]  f_alive_flat,
    output wire [31:0]  f_kind_flat,          // 0 spark, 1 ring, 2 big ring
    output wire [79:0]  f_life_flat,          // 16 x 5 bits
    output wire [63:0]  f_col_flat,           // 16 x 4 bits colour code
    // ---- items ----
    output wire [79:0] i_x_flat, i_y_flat,
    output wire [7:0]  i_alive_flat,
    output wire [23:0] i_type_flat,           // 0 orb 1 heart 2 chest 3 open chest 4 weapon 5 shrine 6 used shrine 7 portal
    output wire [39:0] i_data_flat,           // weapon item: {level, id}

    // ---- one-cycle sound / effect events ----
    output reg         ev_start, ev_shoot, ev_hit, ev_kill, ev_hurt,
    output reg         ev_clear, ev_over, ev_power, ev_boom, ev_open
);
    // =====================================================================
    // Constants
    // =====================================================================
    localparam ST_TITLE = 2'd0, ST_PLAY = 2'd1, ST_OVER = 2'd2;
    localparam NE = 8, NB = 24, NK = 32, NF = 16, NI = 8;
    localparam MAX_HP = 3'd6, MAX_SH = 3'd4, MAX_EN = 8'd200;
    localparam RT_BATTLE = 2'd0, RT_TREASURE = 2'd1, RT_SHRINE = 2'd2, RT_BOSS = 2'd3;
    localparam IT_ORB = 3'd0, IT_HEART = 3'd1, IT_CHEST = 3'd2, IT_CHEST_OPEN = 3'd3,
               IT_WEAPON = 3'd4, IT_SHRINE = 3'd5, IT_SHRINE_USED = 3'd6, IT_PORTAL = 3'd7;
    localparam W_PISTOL = 3'd0, W_SHOTGUN = 3'd1, W_SMG = 3'd2, W_LASER = 3'd3,
               W_FIRE = 3'd4, W_NOVA = 3'd5, W_NONE = 3'd7;
    localparam PH_IDLE = 4'd0, PH_SPAWN = 4'd1, PH_PLAYER = 4'd2, PH_PBUL = 4'd3,
               PH_ENEMY = 4'd4, PH_BOSS = 4'd5, PH_EBUL = 4'd6, PH_ITEM = 4'd7,
               PH_FX = 4'd8, PH_FXB = 4'd9, PH_ROOM = 4'd10;

    integer i, i1, i2, i3, i4;

    // =====================================================================
    // Game objects
    // =====================================================================
    // knights
    reg [9:0] px [0:1];   reg [9:0] py [0:1];
    reg [2:0] php [0:1];  reg [2:0] psh [0:1];  reg [7:0] pen [0:1];
    reg       palive [0:1];
    reg [3:0] pdir [0:1];       // aim direction (16)
    reg       pleft [0:1], pmove [0:1];
    reg [5:0] pinv [0:1];       // invincible frames after a hit
    reg [6:0] prev [0:1];       // revive: frames the partner has stood next to a fallen player
    reg [5:0] pfcd [0:1];       // fire cooldown
    reg [4:0] pdash [0:1];      // >16 dashing, 1..16 cooldown
    reg [1:0] pmuz [0:1];       // muzzle flash frames
    reg [7:0] preg [0:1];       // frames until the shield starts to recharge
    reg [2:0] pw0 [0:1];  reg [2:0] pw1 [0:1];  // weapon slots
    reg [1:0] pl0 [0:1];  reg [1:0] pl1 [0:1];  // weapon levels 0..2
    reg       pslot [0:1];      // which slot is in hand
    reg       pswp [0:1];       // swap button last frame
    reg [2:0] pform [0:1];      // current form
    reg [5:0] ptr [0:1];        // level-up animation frames left (invincible)
    reg [7:0] exp_p0, exp_p1;   // each hero's own EXP (from his own kills)
    reg [5:0] add_xp0, add_xp1;
    reg       xp_own;           // who fired the fireball that is exploding
    // enemies
    reg [9:0] ex [0:NE-1];  reg [9:0] ey [0:NE-1];
    // enemies are circuit / digital components:
    //   0 resistor  (hops at you)            1 op-amp  (keeps away, shoots)
    //   2 capacitor (slow, tough, discharges a ring)   3 LED (flits about)
    //   4 Nexys A7 board (slow, tough, fires a 3-way spread)
    //   5 NAND gate (fires 2 bullets at once)          6 D flip-flop (teleports on its clock, then shoots)
    //   7 7-segment display (counts 3-2-1, then a 5-way burst)
    //   8 MUX (fires a big bullet; the direction steps like a select line)
    //   9 diode (dashes one way, bounces off walls)   10 battery (runs at you, then explodes)
    //  11 transistor (switches OFF: can't be hurt / ON: walks and shoots)
    reg [3:0] etype [0:NE-1];
    reg [4:0] ehp [0:NE-1];
    reg       ealive [0:NE-1];
    reg [4:0] espawn [0:NE-1];  // summoning frames left
    reg [6:0] ecd [0:NE-1];     // attack / LED-turn cooldown
    reg [2:0] eflash [0:NE-1];
    reg [7:0] edet [0:NE-1];    // wall-following frames left
    reg [1:0] edir [0:NE-1];    // wall-following direction 0 up 1 down 2 left 3 right
    reg [3:0] ed16 [0:NE-1];    // LED flying direction
    reg [5:0] eblk [0:NE-1];    // frames in a row pushing into a wall
    reg       eleft [0:NE-1];
    reg       xblk, xmoved;
    // boss
    reg [9:0] bx_b, by_b;
    reg [7:0] bhp, bmax;
    reg       balive;
    reg [6:0] bintro;
    reg [1:0] bpat;
    reg [1:0] boss_k;           // which boss: 0 The CPE Hydra, 1 The Ping, 2 Pelt
    // Pelt's gravity well and crush marks
    reg [7:0] gw_t;  reg [9:0] gw_xr, gw_yr;          // well: frames left, centre
    reg [5:0] gc_t [0:3]; reg [9:0] gc_xr [0:3]; reg [9:0] gc_yr [0:3];   // marks: frames to the slam, centre
    reg [10:0] gtx, gty;
    reg [7:0] btim;
    reg [5:0] bcnt;
    reg [3:0] bang;
    reg [2:0] bflash;
    // player bullets (quarter-pixel positions)
    reg [11:0] bxq [0:NB-1]; reg [11:0] byq [0:NB-1];
    reg [3:0]  bdir [0:NB-1];
    reg [1:0]  bspd [0:NB-1];
    reg [2:0]  bkind [0:NB-1];
    reg [3:0]  bdmg [0:NB-1];
    reg [5:0]  blife [0:NB-1];
    reg        bown [0:NB-1];
    reg        balv [0:NB-1];
    // enemy bullets
    reg [11:0] kxq [0:NK-1]; reg [11:0] kyq [0:NK-1];
    reg [3:0]  kdir [0:NK-1];
    reg        kspd [0:NK-1];
    reg        kbig [0:NK-1];
    reg [2:0]  kpz  [0:NK-1];   // look: 0 orb, 1 pizza slice, 2 whole pizza (splits), 3 rock, 4 void orb (bounces)
    reg [5:0]  kt   [0:NK-1];   // whole pizza: frames until it splits; void orb: bounces left
    reg        kalv [0:NK-1];
    // particles
    reg [9:0]  fx [0:NF-1];  reg [9:0] fy [0:NF-1];
    reg signed [3:0] fvx [0:NF-1]; reg signed [3:0] fvy [0:NF-1];
    reg [4:0]  flife [0:NF-1];
    reg [1:0]  fkind [0:NF-1];
    reg [3:0]  fcol [0:NF-1];
    reg        falv [0:NF-1];
    // items
    reg [9:0]  ix [0:NI-1];  reg [9:0] iy [0:NI-1];
    reg [2:0]  itype [0:NI-1];
    reg [4:0]  idata [0:NI-1];
    reg [6:0]  ilock [0:NI-1];
    reg        ialv [0:NI-1];

    // room / run state
    reg [1:0] waves_left;
    reg [3:0] spawn_left;
    reg [7:0] spawn_tries;
    reg [3:0] spawn_wait;
    reg       pend_chest, pend_portal, pend_shrine, next_floor_req;
    reg [5:0] pend;           // score points still to add (one per clock)
    reg       start_prev;

    // sequencer
    reg [3:0] ph;
    reg [4:0] idx;
    reg [2:0] sub;
    reg [3:0] kc;             // explosion loop counter
    reg [9:0] cx, cy;         // wall-checker candidate (pixels)
    reg [1:0] csz;            // 0 knight/enemy, 1 small bullet, 2 boss, 3 big bullet
    reg signed [4:0] tvy;     // Y velocity saved between the X and Y move steps
    reg [11:0] nbx, nby;      // bullet candidate (quarter pixels)
    reg [9:0] xp_x, xp_y;     // explosion centre
    reg [3:0] xp_dmg;

    // shot spawner (used by knights, enemies and the boss)
    reg [4:0] sh_n;  reg [3:0] sh_dir, sh_step;
    reg [2:0] sh_kind; reg [1:0] sh_spd; reg [3:0] sh_dmg; reg [5:0] sh_life;
    reg       sh_own, sh_en, sh_big;
    reg [2:0] sh_pz;
    reg [9:0] sh_x, sh_y;

    // burst queue (effects waiting to become particles)
    reg [9:0] fq_x [0:3]; reg [9:0] fq_y [0:3];
    reg [1:0] fq_kind [0:3]; reg [3:0] fq_col [0:3]; reg [3:0] fq_n [0:3];
    reg [1:0] fq_wp, fq_rp; reg [2:0] fq_cnt;
    reg [9:0] cb_x, cb_y; reg [3:0] cb_col, cb_n; reg [1:0] cb_wait;

    // =====================================================================
    // Helper functions
    // =====================================================================
    function [9:0] addv(input [9:0] a, input signed [4:0] v);
        addv = a + {{5{v[4]}}, v};
    endfunction
    function [11:0] addq(input [11:0] a, input signed [6:0] v);
        addq = a + {{5{v[6]}}, v};
    endfunction
    function [10:0] absdiff(input [10:0] a, input [10:0] b);
        absdiff = (a > b) ? a - b : b - a;
    endfunction

    // unit vectors of the 16 directions, x8 (0 = right, 4 = up, 8 = left, 12 = down)
    function signed [4:0] ux(input [3:0] d);
        case (d)
            4'd0: ux = 8;   4'd1: ux = 7;   4'd2: ux = 6;   4'd3: ux = 3;
            4'd4: ux = 0;   4'd5: ux = -3;  4'd6: ux = -6;  4'd7: ux = -7;
            4'd8: ux = -8;  4'd9: ux = -7;  4'd10: ux = -6; 4'd11: ux = -3;
            4'd12: ux = 0;  4'd13: ux = 3;  4'd14: ux = 6;  default: ux = 7;
        endcase
    endfunction
    function signed [4:0] uy(input [3:0] d);
        uy = -ux(d - 4'd4);         // -sin(a) = -cos(a - 90 deg): screen y points down
    endfunction
    // velocity in quarter pixels per frame: unit * (spd + 1)  -> 2, 4, 6 or 8 px
    function signed [6:0] velq(input signed [4:0] u, input [1:0] spd);
        case (spd)
            2'd0:    velq = {{2{u[4]}}, u};
            2'd1:    velq = {{1{u[4]}}, u, 1'b0};
            2'd2:    velq = {{2{u[4]}}, u} + {{1{u[4]}}, u, 1'b0};
            default: velq = {u, 2'b0};
        endcase
    endfunction
    // enemy bullets: 2 px (slow) or 3 px (fast) per frame
    function signed [6:0] velk(input signed [4:0] u, input fast);
        velk = fast ? ({{2{u[4]}}, u} + {{3{u[4]}}, u[4:1]}) : {{2{u[4]}}, u};
    endfunction

    // nearest of the 16 directions for a vector
    function [3:0] aim16(input signed [10:0] dx, input signed [10:0] dy);
        reg [10:0] ax, ay; reg [2:0] q;
        begin
            ax = dx[10] ? -dx : dx;
            ay = dy[10] ? -dy : dy;
            if      ({ay, 2'b0} + ay <= {2'b0, ax})              q = 3'd0; // < 11 deg
            else if ({1'b0, ay, 1'b0} + ay <= {1'b0, ax, 1'b0})  q = 3'd1; // < 34 deg
            else if ({1'b0, ay, 1'b0} <= {1'b0, ax, 1'b0} + ax)  q = 3'd2; // < 56 deg
            else if ({2'b0, ay} <= {ax, 2'b0} + ax)              q = 3'd3; // < 79 deg
            else                                                 q = 3'd4;
            if (!dx[10] && dy[10])      aim16 = {1'b0, q};               // right-up
            else if (dx[10] && dy[10])  aim16 = 4'd8 - {1'b0, q};        // left-up
            else if (dx[10])            aim16 = 4'd8 + {1'b0, q};        // left-down
            else                        aim16 = 4'd0 - {1'b0, q};        // right-down
        end
    endfunction

    // 8-way D-pad -> one of the 16 directions
    function [3:0] dir_from_input(input [3:0] in, input [3:0] old);   // {right,left,down,up}
        if (in[3])      dir_from_input = in[0] ? 4'd2  : in[1] ? 4'd14 : 4'd0;
        else if (in[2]) dir_from_input = in[0] ? 4'd6  : in[1] ? 4'd10 : 4'd8;
        else if (in[0]) dir_from_input = 4'd4;
        else if (in[1]) dir_from_input = 4'd12;
        else            dir_from_input = old;
    endfunction

    // ---------------- weapon table ----------------
    function [5:0] w_cd(input [2:0] w, input [1:0] lv);      // frames between shots
        case (w)
            W_PISTOL:  w_cd = 6'd12 - {3'b0, lv, 1'b0};
            W_SHOTGUN: w_cd = 6'd26 - {3'b0, lv, 1'b0};
            W_SMG:     w_cd = 6'd9  - {4'b0, lv};            // multimeter: fast, but not a hose
            W_LASER:   w_cd = 6'd26 - {2'b0, lv, 2'b0};
            W_FIRE:    w_cd = 6'd30 - {2'b0, lv, 2'b0};
            default:   w_cd = 6'd44 - {2'b0, lv, 2'b0};
        endcase
    endfunction
    function [7:0] w_cost(input [2:0] w);                     // energy per shot
        case (w)
            W_PISTOL: w_cost = 8'd0;  W_SHOTGUN: w_cost = 8'd2; W_SMG: w_cost = 8'd2;
            W_LASER:  w_cost = 8'd3;  W_FIRE:    w_cost = 8'd6; default: w_cost = 8'd10;
        endcase
    endfunction
    function [3:0] w_dmg(input [2:0] w, input [1:0] lv);
        case (w)
            W_PISTOL:  w_dmg = 4'd2 + {2'b0, lv};
            W_SHOTGUN: w_dmg = 4'd2 + {3'b0, lv[1]};
            W_SMG:     w_dmg = 4'd1 + {3'b0, |lv};
            W_LASER:   w_dmg = 4'd2 + {2'b0, lv};
            W_FIRE:    w_dmg = 4'd3 + {2'b0, lv};
            default:   w_dmg = 4'd3 + {2'b0, lv};
        endcase
    endfunction
    // ---- levels: the team earns EXP for every kill and both heroes level up ----
    //   resistor / LED 1, op-amp 2, capacitor 3, Nexys A7 5, boss 15 EXP
    //   LV1 student uniform -> LV2 shop jacket at 25 EXP -> LV3 graduation gown at 100 EXP
    localparam [7:0] EXP_LV2 = 8'd25, EXP_LV3 = 8'd100;
    // EXP for a kill: resistor/LED 1, op-amp 2, capacitor 3, Nexys A7 5
    function [5:0] xp_of(input [3:0] t);
        case (t)
            4'd0, 4'd3, 4'd10:       xp_of = 6'd1;   // resistor, LED, battery
            4'd1, 4'd5, 4'd9:        xp_of = 6'd2;   // op-amp, NAND gate, diode
            4'd4:                    xp_of = 6'd5;   // Nexys A7
            default:                 xp_of = 6'd3;   // capacitor, D flip-flop, 7-segment, MUX, transistor
        endcase
    endfunction
    // score for a kill (the first five keep their old values)
    function [5:0] pts_of(input [3:0] t);
        pts_of = (t == 4'd4) ? 6'd5 : (t == 4'd2) ? 6'd3 : (t <= 4'd3) ? 6'd1 : xp_of(t);
    endfunction
    function [4:0] hp_of(input [3:0] t);
        case (t)
            4'd0: hp_of = 5'd4;   4'd1: hp_of = 5'd5;   4'd2: hp_of = 5'd14;  4'd3: hp_of = 5'd3;
            4'd4: hp_of = 5'd12;  4'd5: hp_of = 5'd6;   4'd6: hp_of = 5'd5;   4'd7: hp_of = 5'd8;
            4'd8: hp_of = 5'd7;   4'd9: hp_of = 5'd4;   4'd10: hp_of = 5'd3;  default: hp_of = 5'd8;
        endcase
    endfunction
    // colour of the sparks when it dies
    function [3:0] spark_of(input [3:0] t);
        case (t)
            4'd0: spark_of = 4'd4;  4'd1: spark_of = 4'd6;  4'd2: spark_of = 4'd3;  4'd5: spark_of = 4'd14;
            4'd6: spark_of = 4'd15; 4'd7: spark_of = 4'd8;  4'd8: spark_of = 4'd13; 4'd10: spark_of = 4'd13;
            4'd11: spark_of = 4'd7; default: spark_of = 4'd6;
        endcase
    endfunction
    // which monsters appear (16 slots each, picked by a random 4-bit number)
    //   tier 0: floor 1, first rooms   tier 1: rest of floor 1   tier 2: floor 2   tier 3: floor 3+
    function [3:0] pick_type(input [1:0] tier, input [3:0] r);
        case (tier)
            2'd0: case (r)
                4'd0, 4'd1, 4'd2, 4'd3, 4'd4: pick_type = 4'd0;         // resistor
                4'd5, 4'd6, 4'd7, 4'd8:       pick_type = 4'd3;         // LED
                4'd9, 4'd10, 4'd11:           pick_type = 4'd5;         // NAND gate
                default:                      pick_type = 4'd9;         // diode
            endcase
            2'd1: case (r)
                4'd0, 4'd1, 4'd2:   pick_type = 4'd0;
                4'd3, 4'd4:         pick_type = 4'd3;
                4'd5, 4'd6:         pick_type = 4'd1;                   // op-amp
                4'd7, 4'd8:         pick_type = 4'd5;
                4'd9:               pick_type = 4'd9;
                4'd10, 4'd11:       pick_type = 4'd10;                  // battery
                4'd12, 4'd13:       pick_type = 4'd7;                   // 7-segment
                4'd14:              pick_type = 4'd8;                   // MUX
                default:            pick_type = 4'd4;                   // Nexys A7
            endcase
            2'd2: case (r)
                4'd0:  pick_type = 4'd0;   4'd1:  pick_type = 4'd1;   4'd2:  pick_type = 4'd3;
                4'd3:  pick_type = 4'd2;   4'd4:  pick_type = 4'd5;   4'd5:  pick_type = 4'd6;
                4'd6:  pick_type = 4'd8;   4'd7:  pick_type = 4'd10;  4'd8:  pick_type = 4'd9;
                4'd9:  pick_type = 4'd7;   4'd10: pick_type = 4'd11;  4'd11: pick_type = 4'd1;
                4'd12: pick_type = 4'd2;   4'd13: pick_type = 4'd6;   4'd14: pick_type = 4'd11;
                default: pick_type = 4'd4;
            endcase
            default: case (r)
                4'd0:  pick_type = 4'd1;   4'd1:  pick_type = 4'd2;   4'd2:  pick_type = 4'd4;
                4'd3:  pick_type = 4'd5;   4'd4:  pick_type = 4'd6;   4'd5:  pick_type = 4'd7;
                4'd6:  pick_type = 4'd8;   4'd7:  pick_type = 4'd9;   4'd8:  pick_type = 4'd10;
                4'd9:  pick_type = 4'd11;  4'd10: pick_type = 4'd6;   4'd11: pick_type = 4'd8;
                4'd12: pick_type = 4'd11;  4'd13: pick_type = 4'd7;   4'd14: pick_type = 4'd2;
                default: pick_type = 4'd3;
            endcase
        endcase
    endfunction
    function [2:0] level_of(input [7:0] e);
        level_of = (e >= EXP_LV3) ? 3'd2 : (e >= EXP_LV2) ? 3'd1 : 3'd0;
    endfunction
    // bonuses: LV2 +1 damage and faster energy; LV3 +2 damage, shoots twice as
    // fast, pays half energy and recharges fastest
    function [3:0] f_dmg(input [2:0] f);
        f_dmg = (f == 3'd2) ? 4'd2 : (f == 3'd1) ? 4'd1 : 4'd0;
    endfunction

    // add 1 to a 4-digit BCD number (stops at 9999)
    function [15:0] bcd_inc(input [15:0] v);
        reg [15:0] r; reg c; integer d;
        begin
            r = v; c = 1'b1;
            for (d = 0; d < 4; d = d + 1)
                if (c) begin
                    if (r[4*d +: 4] == 4'd9) r[4*d +: 4] = 4'd0;
                    else begin r[4*d +: 4] = r[4*d +: 4] + 1'b1; c = 1'b0; end
                end
            bcd_inc = c ? 16'h9999 : r;
        end
    endfunction

    // Every room is one of the department's rooms, drawn as a picture
    // (1 department hall, 2 lecture hall, 3 room 1119, 4 Common Room). Each new room - the boss
    // room too - is picked at random, never the same as the room just left.
    // A floor is 3 rooms and then the boss.
    reg  [3:0] room_pic_r, pic_n;
    reg  [3:0] avail;
    localparam [3:0] NPIC = 4'd4;    // number of normal room pictures (5 is the boss arena)
    assign room_pic = room_pic_r;

    // =====================================================================
    // Shared wall checker: 3 x 3 points of the hitbox at (cx, cy).
    // The points are at most 16 px apart, so even a wall that is only one
    // tile (16 px) thick can never slip between them.
    // =====================================================================
    reg [9:0] off0, off1, off2;
    always @* begin
        case (csz)
            2'd0:    begin off0 = 10'd4;  off1 = 10'd16; off2 = 10'd27; end   // knight / enemy (24x24)
            2'd1:    begin off0 = 10'd2;  off1 = 10'd4;  off2 = 10'd5;  end   // small bullet
            2'd2:    begin off0 = 10'd16; off1 = 10'd32; off2 = 10'd47; end   // boss (32x32 feet box)
            default: begin off0 = 10'd2;  off1 = 10'd6;  off2 = 10'd9;  end   // big bullet
        endcase
    end
    wire [9:0] hx0 = cx + off0, hx1 = cx + off1, hx2 = cx + off2;
    wire [9:0] hy0 = cy + off0, hy1 = cy + off1, hy2 = cy + off2;
    wire [8:0] sol;
    genvar gx, gy;
    generate
        for (gy = 0; gy < 3; gy = gy + 1) begin : g_wy
            for (gx = 0; gx < 3; gx = gx + 1) begin : g_wx
                wire [9:0] qx = (gx == 0) ? hx0 : (gx == 1) ? hx1 : hx2;
                wire [9:0] qy = (gy == 0) ? hy0 : (gy == 1) ? hy1 : hy2;
                room_map rm (.pic(room_pic), .tpl(room_tpl), .door_state(door_state), .tx(qx[9:4]), .ty(qy[8:4]), .sx(qx[3]), .sy(qy[3]),
                             .kind(), .solid(sol[3*gy + gx]));
            end
        end
    endgenerate
    assign exp_out = {exp_p1, exp_p0};
    // positions that wrapped below 0 or are past the screen edge are blocked too
    wire offscreen = (hx2 >= 10'd640) || (hy2 >= 10'd480) || (hx0 > hx2) || (hy0 > hy2);
    // the boss flies over the furniture of a picture room; it only has to stay in the room
    wire boss_fly  = (csz == 2'd2) && (room_pic != 3'd0);
    // the golem's thrown pizzas and rocks fly over the furniture too; only the room's walls stop them
    // (all other bullets, the players' included, are stopped by furniture)
    wire thrown    = (ph == PH_EBUL) && (kpz[idx] != 3'd0) && (room_pic != 3'd0);
    wire blocked   = boss_fly ? (cx < 10'd24 || cx > 10'd552 || cy < 10'd104 || cy > 10'd372)
                   : thrown   ? (cx < 10'd20 || cx > 10'd612 || cy < 10'd92 || cy > 10'd452)
                              : ((|sol) | offscreen);

    // =====================================================================
    // Combinational helpers for the object being processed
    // =====================================================================
    wire       cur_p   = idx[0];
    wire [6:0] cur_cmd = cur_p ? p2_cmd : p1_cmd;
    wire [2:0] cur_w   = pslot[cur_p] ? pw1[cur_p] : pw0[cur_p];
    wire [1:0] cur_lv  = pslot[cur_p] ? pl1[cur_p] : pl0[cur_p];
    wire [2:0] cur_f   = pform[cur_p];
    wire [2:0] new_f   = level_of(cur_p ? exp_p1 : exp_p0);
    wire [7:0] cur_cost = (cur_f == 3'd2) ? {1'b0, w_cost(cur_w) >> 1} : w_cost(cur_w);

    // difficulty: floor 1 is the gentle start; from floor 2 the waves get one monster
    // bigger and the monsters fire about 20-25% more often (HP: +2 per floor after the first)
    wire hard = (floor_n >= 4'd2);
    // where a knight stands (py) when lined up with the side doorways of the picture rooms
    // where a room's treasure chest goes
    wire [9:0] chest_x = (room_pic == 4'd4) ? 10'd488 : (room_pic == 4'd7) ? 10'd432 :
                         (room_pic == 4'd8) ? 10'd344 : 10'd304;
    wire [9:0] chest_y = (room_pic == 4'd4) ? 10'd300 : (room_pic == 4'd7) ? 10'd320 :
                         (room_pic == 4'd8) ? 10'd232 : 10'd280;
    wire [9:0] door_ey = (room_pic == 4'd1) ? 10'd272 : 10'd320;                          // E: centre y - 16
    wire [9:0] door_wy = (room_pic == 4'd1) ? 10'd380 : (room_pic == 4'd2) ? 10'd320 : 10'd400;   // W
    // nearest target (live enemy or boss) to the current knight, for auto-aim
    reg [10:0] best_d, d_tmp;
    reg [9:0]  tgt_x, tgt_y;      // target centre
    reg        any_target;
    always @* begin
        best_d = 11'h7FF; tgt_x = 0; tgt_y = 0; any_target = 1'b0;
        for (i1 = 0; i1 < NE; i1 = i1 + 1) begin
            d_tmp = absdiff({1'b0, ex[i1]}, {1'b0, px[cur_p]}) + absdiff({1'b0, ey[i1]}, {1'b0, py[cur_p]});
            if (ealive[i1] && espawn[i1] == 0 && d_tmp < best_d) begin
                best_d = d_tmp; tgt_x = ex[i1] + 10'd16; tgt_y = ey[i1] + 10'd16; any_target = 1'b1;
            end
        end
        d_tmp = absdiff({1'b0, bx_b} + 11'd16, {1'b0, px[cur_p]}) + absdiff({1'b0, by_b} + 11'd16, {1'b0, py[cur_p]});
        if (balive && bintro == 0 && d_tmp < best_d) begin
            tgt_x = bx_b + 10'd32; tgt_y = by_b + 10'd32; any_target = 1'b1;
        end
    end
    // the search result is registered (it is used two clocks later, in sub-step 2), so the
    // long compare chain and the angle maths each get a clock of their own
    reg [9:0] tgt_xr, tgt_yr; reg any_target_r;
    always @(posedge clk) begin tgt_xr <= tgt_x; tgt_yr <= tgt_y; any_target_r <= any_target; end
    wire [3:0] aim_dir = aim16($signed({1'b0, tgt_xr}) - $signed({1'b0, px[cur_p] + 10'd16}),
                               $signed({1'b0, tgt_yr}) - $signed({1'b0, py[cur_p] + 10'd16}));

    // can knight p be hurt right now?
    wire hurtable0 = palive[0] && (pinv[0] == 0) && (ptr[0] == 0) && (pdash[0] <= 5'd16);
    wire hurtable1 = palive[1] && two_p && (pinv[1] == 0) && (ptr[1] == 0) && (pdash[1] <= 5'd16);

    // the knight an enemy goes after: odd enemies chase P2 when both are alive
    wire       tgt   = two_p && palive[1] && (!palive[0] || idx[0]);
    wire [9:0] tpx   = px[tgt] + 10'd16, tpy = py[tgt] + 10'd16;            // knight centre
    wire signed [10:0] tdx = $signed({1'b0, px[tgt]}) - $signed({1'b0, ex[idx[2:0]]});
    wire signed [10:0] tdy = $signed({1'b0, py[tgt]}) - $signed({1'b0, ey[idx[2:0]]});
    wire signed [10:0] bdx = $signed({1'b0, tpx}) - $signed({1'b0, bx_b + 10'd32});
    wire signed [10:0] bdy = $signed({1'b0, tpy}) - $signed({1'b0, by_b + 10'd32});
    // The Hydra's three heads (centres from bx_b, by_b): left (-20, -31), middle (33, -58),
    // right (86, -31). It fires from one head at a time, taking turns (hhead).
    reg  [1:0] hhead;
    wire signed [10:0] hh_ox = (hhead == 2'd0) ? -11'sd20 : (hhead == 2'd1) ? 11'sd33 : 11'sd86;
    wire signed [10:0] hh_oy = (hhead == 2'd1) ? -11'sd58 : -11'sd31;
    wire signed [10:0] hh_x  = $signed({1'b0, bx_b}) + hh_ox, hh_y = $signed({1'b0, by_b}) + hh_oy;
    wire signed [10:0] hbdx  = $signed({1'b0, tpx}) - hh_x, hbdy = $signed({1'b0, tpy}) - hh_y;
    // shot origin: the head centre less half a bullet, kept inside the room
    wire [9:0] hh_sx = (hh_x < 11'sd21) ? 10'd16 : (hh_x > 11'sd613) ? 10'd608 : hh_x[9:0] - 10'd5;
    wire [9:0] hh_sy = (hh_y < 11'sd45) ? 10'd40 : hh_y[9:0] - 10'd5;

    // free slots (priority encoders)
    reg [4:0] free_b, free_k; reg [3:0] free_f; reg [2:0] free_i;
    reg       has_b, has_k, has_f, has_i;
    always @* begin
        free_b = 0; has_b = 0;
        for (i2 = NB - 1; i2 >= 0; i2 = i2 - 1) if (!balv[i2]) begin free_b = i2[4:0]; has_b = 1; end
        free_k = 0; has_k = 0;
        for (i2 = NK - 1; i2 >= 0; i2 = i2 - 1) if (!kalv[i2]) begin free_k = i2[4:0]; has_k = 1; end
        free_f = 0; has_f = 0;
        for (i2 = NF - 1; i2 >= 0; i2 = i2 - 1) if (!falv[i2]) begin free_f = i2[3:0]; has_f = 1; end
        free_i = 0; has_i = 0;
        for (i2 = NI - 1; i2 >= 0; i2 = i2 - 1) if (!ialv[i2]) begin free_i = i2[2:0]; has_i = 1; end
    end

    // which enemy / boss does the player bullet candidate (nbx, nby) hit?
    wire [9:0]  nb_px = nbx[11:2], nb_py = nby[11:2];
    wire        nb_big = (bkind[idx] == W_LASER) || (bkind[idx] == W_FIRE);
    wire [10:0] nb_cx = {1'b0, nb_px} + (nb_big ? 11'd6 : 11'd4);
    wire [10:0] nb_cy = {1'b0, nb_py} + (nb_big ? 11'd6 : 11'd4);
    reg [2:0] hit_e; reg hit_any;
    always @* begin
        hit_e = 0; hit_any = 0;
        for (i3 = NE - 1; i3 >= 0; i3 = i3 - 1)
            if (ealive[i3] && espawn[i3] == 0 &&
                absdiff(nb_cx, {1'b0, ex[i3]} + 11'd16) < 11'd16 &&
                absdiff(nb_cy, {1'b0, ey[i3]} + 11'd16) < 11'd16) begin
                hit_e = i3[2:0]; hit_any = 1;
            end
    end
    // the Hydra's three big heads stick out of its 64x64 body: its hit box is wider and taller
    wire hit_boss = balive && bintro == 0 &&
                    ((boss_k == 2'd0) ?
                       (absdiff(nb_cx, {1'b0, bx_b} + 11'd33) < 11'd80 &&    // heads x -47..113
                        absdiff(nb_cy + 11'd13, {1'b0, by_b}) < 11'd77) :     //       y -90..63
                       (absdiff(nb_cx, {1'b0, bx_b} + 11'd32) < 11'd28 &&
                        absdiff(nb_cy, {1'b0, by_b} + 11'd32) < 11'd28));

    // enemy bullet candidate hitting a knight
    wire [10:0] nk_cx = {1'b0, nbx[11:2]} + (kbig[idx] ? 11'd6 : 11'd4);
    wire [10:0] nk_cy = {1'b0, nby[11:2]} + (kbig[idx] ? 11'd6 : 11'd4);
    wire shot0 = hurtable0 && absdiff(nk_cx, {1'b0, px[0]} + 11'd16) < 11'd12 &&
                              absdiff(nk_cy, {1'b0, py[0]} + 11'd16) < 11'd12;
    wire shot1 = hurtable1 && absdiff(nk_cx, {1'b0, px[1]} + 11'd16) < 11'd12 &&
                              absdiff(nk_cy, {1'b0, py[1]} + 11'd16) < 11'd12;

    // current enemy / boss body touching a knight
    wire touch0 = hurtable0 && absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[0]}) < 11'd22 &&
                               absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[0]}) < 11'd22;
    wire touch1 = hurtable1 && absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[1]}) < 11'd22 &&
                               absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[1]}) < 11'd22;
    // a knight touching the Hydra's heads gets hurt too (within 26 px of a head centre)
    function hydra_head_touch(input [9:0] kx, input [9:0] ky);
        hydra_head_touch = boss_k == 2'd0 && (
            (absdiff({1'b0, kx} + 11'd36, {1'b0, bx_b}) < 11'd26 && absdiff({1'b0, ky} + 11'd47, {1'b0, by_b}) < 11'd26) ||
            (absdiff({1'b0, kx} + 11'd16, {1'b0, bx_b} + 11'd33) < 11'd26 && absdiff({1'b0, ky} + 11'd74, {1'b0, by_b}) < 11'd26) ||
            (absdiff({1'b0, kx} + 11'd16, {1'b0, bx_b} + 11'd86) < 11'd26 && absdiff({1'b0, ky} + 11'd47, {1'b0, by_b}) < 11'd26));
    endfunction
    wire btouch0 = hurtable0 && ((absdiff({1'b0, bx_b} + 11'd32, {1'b0, px[0]} + 11'd16) < 11'd36 &&
                                  absdiff({1'b0, by_b} + 11'd32, {1'b0, py[0]} + 11'd16) < 11'd36) ||
                                 hydra_head_touch(px[0], py[0]));
    wire btouch1 = hurtable1 && ((absdiff({1'b0, bx_b} + 11'd32, {1'b0, px[1]} + 11'd16) < 11'd36 &&
                                  absdiff({1'b0, by_b} + 11'd32, {1'b0, py[1]} + 11'd16) < 11'd36) ||
                                 hydra_head_touch(px[1], py[1]));

    // current item touching a knight (small items 16x16, others 32x32)
    wire [2:0]  ci  = idx[2:0];
    wire        ism = (itype[ci] == IT_ORB) || (itype[ci] == IT_HEART);
    wire [10:0] icx = {1'b0, ix[ci]} + (ism ? 11'd8 : 11'd16);
    wire [10:0] icy = {1'b0, iy[ci]} + (ism ? 11'd8 : 11'd16);
    wire [10:0] id0 = absdiff(icx, {1'b0, px[0]} + 11'd16) + absdiff(icy, {1'b0, py[0]} + 11'd16);
    wire [10:0] id1 = absdiff(icx, {1'b0, px[1]} + 11'd16) + absdiff(icy, {1'b0, py[1]} + 11'd16);
    wire        ip0 = palive[0] && absdiff(icx, {1'b0, px[0]} + 11'd16) < (ism ? 11'd18 : 11'd26) &&
                                   absdiff(icy, {1'b0, py[0]} + 11'd16) < (ism ? 11'd18 : 11'd26);
    wire        ip1 = palive[1] && two_p &&
                                   absdiff(icx, {1'b0, px[1]} + 11'd16) < (ism ? 11'd18 : 11'd26) &&
                                   absdiff(icy, {1'b0, py[1]} + 11'd16) < (ism ? 11'd18 : 11'd26);
    wire        inear1 = palive[1] && two_p && (!palive[0] || id1 < id0);  // magnet target
    wire [9:0]  mtx = (inear1 ? px[1] : px[0]) + (ism ? 10'd8 : 10'd0);
    wire [9:0]  mty = (inear1 ? py[1] : py[0]) + (ism ? 10'd8 : 10'd0);
    wire [10:0] mdist = inear1 ? id1 : id0;
    wire        ipick = ip0 | ip1;
    wire        ipp   = !ip0;                    // which knight picks it up (P1 first)

    reg any_enemy_alive;
    always @* begin
        any_enemy_alive = 1'b0;
        for (i4 = 0; i4 < NE; i4 = i4 + 1) any_enemy_alive = any_enemy_alive | ealive[i4];
    end

    // explosion loop: is target kc inside the blast (Chebyshev distance)?
    wire [10:0] xe_cx = (kc == 4'd8) ? {1'b0, bx_b} + 11'd32 : {1'b0, ex[kc[2:0]]} + 11'd16;
    wire [10:0] xe_cy = (kc == 4'd8) ? {1'b0, by_b} + 11'd32 : {1'b0, ey[kc[2:0]]} + 11'd16;
    wire        in_blast = absdiff(xe_cx, {1'b0, xp_x}) < 11'd56 && absdiff(xe_cy, {1'b0, xp_y}) < 11'd56;

    wire start_edge = start_btn & ~start_prev;
    wire sh_done    = (sh_n == 0) || (sh_en ? !has_k : !has_b);

    // =====================================================================
    // Main sequential logic
    // =====================================================================
    // blocking temporaries (only valid inside one clock)
    reg  [5:0] add_pts;
    reg  [1:0] hurt0, hurt1;            // damage to each knight this clock
    reg        bp_v; reg [9:0] bp_x, bp_y; reg [1:0] bp_kind; reg [3:0] bp_col, bp_n;  // burst push
    reg        fq_pop;
    reg  signed [4:0] vx, vy;
    reg  [2:0] sp;
    reg  [5:0] sx, sy;
    reg  [3:0] ntype;
    reg  [5:0] spawn_hp;
    reg  [4:0] kdmg;                    // damage being dealt
    reg  [2:0] nw; reg [1:0] nl;        // weapon item contents
    reg  [2:0] m3;
    reg  [3:0] m4;
    reg  [10:0] ttx, tty;               // D flip-flop teleport target
    reg  [3:0] wave_n;
    reg        go_v; reg [1:0] go_side;

    task next_obj(input [4:0] last_idx, input [3:0] next_ph);
        begin
            sub <= 3'd0;
            if (idx == last_idx) begin idx <= 5'd0; ph <= next_ph; end
            else idx <= idx + 1'b1;
        end
    endtask

    task push_burst(input [9:0] x, input [9:0] y, input [1:0] k, input [3:0] c, input [3:0] n);
        begin bp_v = 1'b1; bp_x = x; bp_y = y; bp_kind = k; bp_col = c; bp_n = n; end
    endtask

    // spawn one bullet from the shot spawner
    task shot_one;
        begin
            if (sh_en) begin
                kxq[free_k] <= {sh_x, 2'b0}; kyq[free_k] <= {sh_y, 2'b0};
                kdir[free_k] <= sh_dir; kspd[free_k] <= sh_spd[0]; kbig[free_k] <= sh_big;
                kpz[free_k] <= sh_pz; kt[free_k] <= (sh_pz == 3'd4) ? 6'd3 : 6'd42;
                kalv[free_k] <= 1'b1;
            end else begin
                bxq[free_b] <= {sh_x, 2'b0}; byq[free_b] <= {sh_y, 2'b0};
                bdir[free_b] <= sh_dir; bspd[free_b] <= sh_spd; bkind[free_b] <= sh_kind;
                bdmg[free_b] <= sh_dmg; blife[free_b] <= sh_life; bown[free_b] <= sh_own;
                balv[free_b] <= 1'b1;
            end
            sh_dir <= sh_dir + sh_step;
            sh_n   <= sh_n - 1'b1;
        end
    endtask

    // hurt enemy e by d (one enemy per clock): kill, score, drops, sparks
    task hurt_enemy(input [2:0] e, input [4:0] d, input who);   // who: the player who hit it
        begin
            eflash[e] <= 3'd4;
            if (etype[e] == 4'd11 && !(frame_cnt[7] ^ e[0])) begin
                ev_hit <= 1'b1;                    // a switched-OFF transistor: the shot bounces off
            end else if (ehp[e] <= d) begin
                ealive[e] <= 1'b0;
                add_pts = add_pts + pts_of(etype[e]);
                // EXP goes to the player whose shot made the kill
                if (who) add_xp1 = add_xp1 + xp_of(etype[e]);
                else     add_xp0 = add_xp0 + xp_of(etype[e]);
                push_burst(ex[e] + 10'd16, ey[e] + 10'd16, 2'd0, spark_of(etype[e]),
                           (etype[e] == 4'd4) ? 4'd12 : 4'd8);
                ev_kill <= 1'b1;
                // drops: energy orb 3/4 of the time, sometimes a heart
                if (has_i && rnd[6:5] != 2'd0) begin
                    ix[free_i] <= ex[e] + 10'd8; iy[free_i] <= ey[e] + 10'd8;
                    itype[free_i] <= (rnd[11:8] == 4'd0) ? IT_HEART : IT_ORB;
                    idata[free_i] <= 0; ilock[free_i] <= 7'd20; ialv[free_i] <= 1'b1;
                end
            end else begin
                ehp[e] <= ehp[e] - d;
                ev_hit <= 1'b1;
            end
        end
    endtask

    // The Hydra is big and easy to hit, so it takes only two thirds of the damage
    // (d - d/3, d/3 = d * 171 >> 9): like having 1.5x the HP of the other bosses.
    function [4:0] boss_dmg(input [4:0] d, input hydra);
        reg [12:0] q;
        begin q = d * 9'd171; boss_dmg = hydra ? d - q[12:9] : d; end
    endfunction
    task hurt_boss(input [4:0] d0, input who);
        reg [4:0] d;
        begin
            d = boss_dmg(d0, boss_k == 2'd0);
            bflash <= 3'd3;
            if (bhp <= {3'b0, d}) begin
                bhp <= 0; balive <= 1'b0;
                gw_t <= 0; gc_t[0] <= 0; gc_t[1] <= 0; gc_t[2] <= 0; gc_t[3] <= 0;
                add_pts = add_pts + 6'd50;
                if (who) add_xp1 = add_xp1 + 6'd15; else add_xp0 = add_xp0 + 6'd15;
                push_burst(bx_b + 10'd32, by_b + 10'd32, 2'd2, 4'd7, 4'd15);
                shake_t <= 4'd15; flash_t <= 4'd10;
                ev_boom <= 1'b1;
            end else begin
                bhp <= bhp - {3'b0, d};
                ev_hit <= 1'b1;
            end
        end
    endtask

    // ------------------------------------------------------------------
    // Enter a new room through the door on side exit_side of the old room
    // ------------------------------------------------------------------
    task enter_room(input [1:0] rtype, input [1:0] exit_side, input [2:0] ridx);
        reg [1:0] es; reg [3:0] ex_mask; reg [7:0] ds; reg [1:0] d0, d1, d2, d3;
        integer j;
        begin
            es = exit_side ^ 2'd2;                  // we come in on the opposite side
            case (es)
                2'd0: begin px[0] <= 10'd304; py[0] <= 10'd52;  px[1] <= 10'd344; py[1] <= 10'd52;  end
                2'd1: begin px[0] <= 10'd584; py[0] <= 10'd240; px[1] <= 10'd584; py[1] <= 10'd196; end
                2'd2: begin px[0] <= 10'd304; py[0] <= 10'd420; px[1] <= 10'd344; py[1] <= 10'd420; end
                default: begin px[0] <= 10'd24; py[0] <= 10'd240; px[1] <= 10'd24; py[1] <= 10'd196; end
            endcase
            // exits: a random 1-3 of the three other sides
            ex_mask = {rnd[3], rnd[2], rnd[1], rnd[0]} & ~(4'b0001 << es);
            if (ex_mask == 4'b0000) ex_mask = 4'b0001 << exit_side;
            // pick the next room at random, not the one we are in
            // normal rooms: 1-4, 6, 7 and 8 (5 is the boss arena)
            case (rnd[8:6])
                3'd4:    pic_n = 4'd6;
                3'd5:    pic_n = 4'd7;
                3'd6:    pic_n = 4'd8;
                3'd7:    pic_n = rnd[9] ? 4'd8 : 4'd6;
                default: pic_n = {2'b0, rnd[7:6]} + 4'd1;
            endcase
            if (pic_n == room_pic_r) pic_n = (room_pic_r == 4'd8) ? 4'd1 : (room_pic_r == NPIC) ? 4'd6 : room_pic_r + 4'd1;
            if (rtype == RT_BOSS) pic_n = 4'd5;                 // bosses are fought in the open arena
            room_pic_r <= pic_n;
            begin
                // start in a free spot of that room; its only door is at the bottom
                if (pic_n == 3'd1) begin          // classroom: between the two rows of tables
                    px[0] <= 10'd288; py[0] <= 10'd264; px[1] <= 10'd336; py[1] <= 10'd264;
                end else if (pic_n == 3'd2) begin // lecture hall: centre aisle, behind the benches
                    px[0] <= 10'd288; py[0] <= 10'd376; px[1] <= 10'd328; py[1] <= 10'd376;
                end else if (pic_n == 3'd3 || pic_n == 3'd5) begin // room 1119 / arena: front strip
                    px[0] <= 10'd288; py[0] <= 10'd384; px[1] <= 10'd328; py[1] <= 10'd384;
                end else begin                  // Common Room: in front of the big table
                    px[0] <= 10'd288; py[0] <= 10'd400; px[1] <= 10'd328; py[1] <= 10'd400;
                end
                // which doorways this room has ({W, S, E, N}); a random set of them opens
                avail = (pic_n == 3'd1) ? 4'b1110 : (pic_n == 3'd2) ? 4'b1110 :
                        (pic_n == 3'd3) ? 4'b1100 : (pic_n >= 4'd6) ? 4'b0100 : 4'b0101;
                ex_mask = rnd[3:0] & avail;
                if (ex_mask == 4'b0000) ex_mask = 4'b0100;
            end
            if (rtype == RT_BOSS) ex_mask = 4'b0000;           // the portal is the only way on
            // what lies behind each exit
            d0 = (rnd[9:8]   == 2'd3) ? RT_SHRINE : (rnd[9:8]   == 2'd2) ? RT_TREASURE : RT_BATTLE;
            d1 = (rnd[11:10] == 2'd3) ? RT_SHRINE : (rnd[11:10] == 2'd2) ? RT_TREASURE : RT_BATTLE;
            d2 = (rnd[13:12] == 2'd3) ? RT_SHRINE : (rnd[13:12] == 2'd2) ? RT_TREASURE : RT_BATTLE;
            d3 = (rnd[15:14] == 2'd3) ? RT_SHRINE : (rnd[15:14] == 2'd2) ? RT_TREASURE : RT_BATTLE;
            if (ridx >= 3'd3) begin d0 = RT_BOSS; d1 = RT_BOSS; d2 = RT_BOSS; d3 = RT_BOSS; end   // 3 rooms, then the boss
            door_dest <= {d3, d2, d1, d0};
            // battle and boss rooms lock their exits until cleared
            for (j = 0; j < 4; j = j + 1)
                ds[2*j +: 2] = ex_mask[j] ? ((rtype == RT_BATTLE) ? 2'd1 : 2'd2) : 2'd0;
            door_state <= ds;

            room_type <= rtype;
            room_idx  <= ridx;
            room_tpl  <= (rtype == RT_BATTLE && ridx != 3'd1) ? ((rnd[6:4] == 3'd0) ? 3'd4 : rnd[6:4]) :
                         (rtype == RT_BOSS) ? 3'd1 : 3'd0;
            for (j = 0; j < NB; j = j + 1) balv[j] <= 1'b0;
            for (j = 0; j < NK; j = j + 1) kalv[j] <= 1'b0;
            for (j = 0; j < NE; j = j + 1) ealive[j] <= 1'b0;
            for (j = 0; j < NI; j = j + 1) ialv[j] <= 1'b0;
            balive <= 1'b0;
            pend_chest <= 1'b0; pend_portal <= 1'b0; pend_shrine <= 1'b0;
            spawn_tries <= 0; spawn_wait <= 0;
            banner_t <= 8'd100;
            case (rtype)
                RT_BATTLE: begin
                    room_clear  <= 1'b0;
                    wave_n      = 4'd3 + floor_n + {3'b0, hard} + {2'b0, ridx[2:1]};
                    spawn_left  <= (wave_n > 4'd8) ? 4'd8 : wave_n;
                    waves_left  <= (floor_n >= 4'd3) ? 2'd2 : (floor_n >= 4'd2 || ridx >= 3'd3) ? 2'd1 : 2'd0;
                    banner_kind <= 4'd1;
                end
                RT_TREASURE: begin
                    room_clear <= 1'b1; spawn_left <= 0; waves_left <= 0;
                    pend_chest <= 1'b1; banner_kind <= 4'd3;
                end
                RT_SHRINE: begin
                    room_clear <= 1'b1; spawn_left <= 0; waves_left <= 0;
                    pend_shrine <= 1'b1; banner_kind <= 4'd4;
                end
                default: begin                       // boss
                    room_clear <= 1'b0; spawn_left <= 0; waves_left <= 0;
                    balive <= 1'b1; bx_b <= 10'd288; by_b <= (floor_n >= 4'd3) ? 10'd150 : 10'd112;   // the Hydra's heads need room above
                    boss_k <= (floor_n == 4'd1) ? 2'd1 : (floor_n == 4'd2) ? 2'd2 : 2'd0;   // 1 golem, 2 professor, then hydra
                    gw_t <= 0; gc_t[0] <= 0; gc_t[1] <= 0; gc_t[2] <= 0; gc_t[3] <= 0;
                    bmax   <= (floor_n >= 4'd4) ? 8'd255 : 8'd150 + {floor_n[1:0] - 2'd1, 5'b0} + {floor_n[1:0] - 2'd1, 3'b0};
                    bhp    <= (floor_n >= 4'd4) ? 8'd255 : 8'd150 + {floor_n[1:0] - 2'd1, 5'b0} + {floor_n[1:0] - 2'd1, 3'b0};
                    bintro <= 7'd100; bpat <= 0; btim <= 8'd30; bcnt <= 0; bang <= 0; bflash <= 0;
                    banner_kind <= 4'd2;
                end
            endcase
        end
    endtask

    // knight p picks up the weapon item in slot ci
    task pick_weapon(input pp);
        reg [2:0] cw; reg [1:0] cl; reg [2:0] ow;
        begin
            nw = idata[ci][2:0]; nl = idata[ci][4:3];
            cw = pslot[pp] ? pw1[pp] : pw0[pp];
            cl = pslot[pp] ? pl1[pp] : pl0[pp];
            ow = pslot[pp] ? pw0[pp] : pw1[pp];
            if (nw == cw) begin
                // same weapon: level up!
                nl = (cl == 2'd2 || nl > cl) ? 2'd2 : cl + 1'b1;
                if (pslot[pp]) pl1[pp] <= nl; else pl0[pp] <= nl;
                ialv[ci] <= 1'b0;
            end else if (ow == W_NONE) begin
                // free hand: take it into the other slot and switch to it
                if (pslot[pp]) begin pw0[pp] <= nw; pl0[pp] <= nl; end
                else           begin pw1[pp] <= nw; pl1[pp] <= nl; end
                pslot[pp] <= ~pslot[pp];
                ialv[ci] <= 1'b0;
            end else begin
                // both hands full: swap with the weapon in hand (old one stays on the floor)
                if (pslot[pp]) begin pw1[pp] <= nw; pl1[pp] <= nl; end
                else           begin pw0[pp] <= nw; pl0[pp] <= nl; end
                idata[ci] <= {cl, cw};
                ilock[ci] <= 7'd90;
            end
            banner_kind <= 4'd5; banner_arg <= {nl, nw}; banner_t <= 8'd120;
            flash_t <= 4'd6;
            push_burst(px[pp] + 10'd16, py[pp] + 10'd16, 2'd2, 4'd7, 4'd12);
            ev_power <= 1'b1;
        end
    endtask

    always @(posedge clk) begin
        ev_start <= 1'b0; ev_shoot <= 1'b0; ev_hit <= 1'b0; ev_kill <= 1'b0; ev_hurt <= 1'b0;
        ev_clear <= 1'b0; ev_over <= 1'b0; ev_power <= 1'b0; ev_boom <= 1'b0; ev_open <= 1'b0;
        add_pts = 6'd0; add_xp0 = 6'd0; add_xp1 = 6'd0; hurt0 = 2'd0; hurt1 = 2'd0;
        bp_v = 1'b0; bp_x = 0; bp_y = 0; bp_kind = 0; bp_col = 0; bp_n = 0;
        fq_pop = 1'b0;

        if (rst) begin
            state <= ST_TITLE; ph <= PH_IDLE; idx <= 0; sub <= 0; kc <= 0;
            two_p <= 0; floor_n <= 4'd1; room_idx <= 3'd1; room_type <= RT_BATTLE; room_tpl <= 0;
            door_state <= 0; door_dest <= 0; room_clear <= 0;
            banner_t <= 0; banner_kind <= 0; banner_arg <= 0; flash_t <= 0; shake_t <= 0;
            score <= 0; hiscore <= 0; frame_cnt <= 0; pend <= 0; start_prev <= 1'b1; exp_p0 <= 0; exp_p1 <= 0; xp_own <= 0; room_pic_r <= 4'd1;
            waves_left <= 0; spawn_left <= 0; spawn_tries <= 0; spawn_wait <= 0;
            pend_chest <= 0; pend_portal <= 0; pend_shrine <= 0; next_floor_req <= 0;
            cx <= 0; cy <= 0; csz <= 0; tvy <= 0; nbx <= 0; nby <= 0;
            xblk <= 0; xmoved <= 0; xp_x <= 0; xp_y <= 0; xp_dmg <= 0;
            sh_n <= 0; sh_dir <= 0; sh_step <= 0; sh_kind <= 0; sh_spd <= 0; sh_dmg <= 0;
            sh_life <= 0; sh_own <= 0; sh_en <= 0; sh_big <= 0; sh_x <= 0; sh_y <= 0;
            fq_wp <= 0; fq_rp <= 0; fq_cnt <= 0; cb_x <= 0; cb_y <= 0; cb_col <= 0; cb_n <= 0; cb_wait <= 0;
            bx_b <= 0; by_b <= 0; bhp <= 0; bmax <= 8'd1; balive <= 0; bintro <= 0; boss_k <= 0;
            gw_t <= 0; gw_xr <= 0; gw_yr <= 0;
            for (i = 0; i < 4; i = i + 1) begin gc_t[i] <= 0; gc_xr[i] <= 0; gc_yr[i] <= 0; end
            bpat <= 0; btim <= 0; bcnt <= 0; bang <= 0; bflash <= 0; hhead <= 0;
            for (i = 0; i < 2; i = i + 1) begin
                px[i] <= 10'd24; py[i] <= 10'd240; php[i] <= MAX_HP; psh[i] <= MAX_SH; pen[i] <= MAX_EN;
                palive[i] <= 0; pdir[i] <= 0; pleft[i] <= 0; pmove[i] <= 0; pinv[i] <= 0; pfcd[i] <= 0;
                prev[i] <= 0;
                pdash[i] <= 0; pmuz[i] <= 0; preg[i] <= 0; pw0[i] <= W_PISTOL; pw1[i] <= W_NONE;
                pl0[i] <= 0; pl1[i] <= 0; pslot[i] <= 0; pswp[i] <= 0;
                pform[i] <= 0; ptr[i] <= 0;
            end
            for (i = 0; i < NE; i = i + 1) begin
                ex[i] <= 0; ey[i] <= 0; etype[i] <= 0; ehp[i] <= 0; ealive[i] <= 0; espawn[i] <= 0;
                ecd[i] <= 0; eflash[i] <= 0; edet[i] <= 0; edir[i] <= 0; ed16[i] <= 0; eblk[i] <= 0; eleft[i] <= 0;
            end
            for (i = 0; i < NB; i = i + 1) begin
                bxq[i] <= 0; byq[i] <= 0; bdir[i] <= 0; bspd[i] <= 0; bkind[i] <= 0; bdmg[i] <= 0;
                blife[i] <= 0; bown[i] <= 0; balv[i] <= 0;
            end
            for (i = 0; i < NK; i = i + 1) begin
                kxq[i] <= 0; kyq[i] <= 0; kdir[i] <= 0; kspd[i] <= 0; kbig[i] <= 0; kalv[i] <= 0;
            end
            for (i = 0; i < NF; i = i + 1) begin
                fx[i] <= 0; fy[i] <= 0; fvx[i] <= 0; fvy[i] <= 0; flife[i] <= 0; fkind[i] <= 0; fcol[i] <= 0; falv[i] <= 0;
            end
            for (i = 0; i < NI; i = i + 1) begin
                ix[i] <= 0; iy[i] <= 0; itype[i] <= 0; idata[i] <= 0; ilock[i] <= 0; ialv[i] <= 0;
            end
            for (i = 0; i < 4; i = i + 1) begin
                fq_x[i] <= 0; fq_y[i] <= 0; fq_kind[i] <= 0; fq_col[i] <= 0; fq_n[i] <= 0;
            end
        end else begin
            // ==========================================================
            // once per frame: menus, timers, start the update sequence
            // ==========================================================
            if (frame_tick) begin
                start_prev <= start_btn;
                frame_cnt  <= frame_cnt + 1'b1;
                if (banner_t != 0) banner_t <= banner_t - 1'b1;
                if (flash_t  != 0) flash_t  <= flash_t - 1'b1;
                if (shake_t  != 0) shake_t  <= shake_t - 1'b1;
                case (state)
                ST_TITLE: if (start_edge) begin
                    state <= ST_PLAY;
                    two_p <= two_player_sw;
                    score <= 0; pend <= 0; floor_n <= 4'd1; exp_p0 <= 0; exp_p1 <= 0;
                    for (i = 0; i < 2; i = i + 1) begin
                        palive[i] <= (i == 0) ? 1'b1 : two_player_sw;
                        php[i] <= MAX_HP; psh[i] <= MAX_SH; pen[i] <= MAX_EN;
                        pinv[i] <= 0; pfcd[i] <= 6'd10; pdash[i] <= 0; preg[i] <= 0;
                        prev[i] <= 0;
                        pw0[i] <= W_PISTOL; pl0[i] <= 0; pw1[i] <= W_NONE; pl1[i] <= 0; pslot[i] <= 0;
                        pform[i] <= 0; ptr[i] <= 0;
                    end
                    next_floor_req <= 1'b0;
                    enter_room(RT_BATTLE, 2'd1, 3'd1);
                    ev_start <= 1'b1;
                end
                ST_PLAY: if (quit) begin
                    // left from the pause menu: keep the high score, back to the title
                    if (score > hiscore) hiscore <= score;
                    state <= ST_TITLE; ph <= PH_IDLE;
                end else if (!pause) begin
                    ph  <= (spawn_left != 0) ? PH_SPAWN : PH_PLAYER;
                    idx <= 0; sub <= 0;
                end
                ST_OVER: begin
                    if (score > hiscore) hiscore <= score;
                    if (start_edge) state <= ST_TITLE;
                end
                default: state <= ST_TITLE;
                endcase
            end

            // ==========================================================
            // the update sequencer (runs during vblank)
            // ==========================================================
            else if (state == ST_PLAY) begin
                case (ph)
                // ---------------------------------------------- spawn
                PH_SPAWN: begin
                    if (spawn_left == 0 || idx == NE || spawn_tries == 8'hFF) begin
                        spawn_left <= 0;
                        ph <= PH_PLAYER; idx <= 0; sub <= 0;
                    end else if (sub == 0) begin
                        spawn_wait <= spawn_wait + 1'b1;
                        if (spawn_wait == 4'hF) begin
                            spawn_tries <= spawn_tries + 1'b1;
                            sx = {1'b0, rnd[4:0]} + 6'd3;     // tile 3..34
                            sy = {1'b0, rnd[9:5]} + 6'd4;     // tile 4..35
                            // not on top of a knight
                            if (sy <= 6'd26 &&
                                absdiff({1'b0, sx, 4'b0}, {1'b0, px[0]}) + absdiff({1'b0, sy[4:0], 4'b0}, {1'b0, py[0]}) > 11'd140 &&
                                (!two_p || absdiff({1'b0, sx, 4'b0}, {1'b0, px[1]}) + absdiff({1'b0, sy[4:0], 4'b0}, {1'b0, py[1]}) > 11'd140)) begin
                                cx <= {sx[5:0], 4'b0}; cy <= {sy[4:0], 4'b0}; csz <= 0;
                                sub <= 3'd1;
                            end
                        end
                    end else begin
                        if (!blocked) begin
                            m4 = rnd[14:11];
                            // which components appear: easy ones first, the tougher ones as the floors go on
                            ntype = pick_type((floor_n == 4'd1 && room_idx <= 3'd2) ? 2'd0 :
                                              (floor_n == 4'd1) ? 2'd1 : (floor_n == 4'd2) ? 2'd2 : 2'd3, m4);
                            ex[idx[2:0]] <= cx; ey[idx[2:0]] <= cy;
                            etype[idx[2:0]] <= ntype;
                            // HP: the monster's base, +2 for every floor after the first (max 31)
                            spawn_hp = {1'b0, hp_of(ntype)} + ({3'b0, floor_n[2:0]} - 6'd1) * 6'd2;
                            ehp[idx[2:0]] <= (spawn_hp > 6'd31) ? 5'd31 : spawn_hp[4:0];
                            espawn[idx[2:0]] <= 5'd30;
                            ecd[idx[2:0]] <= 7'd60 + {2'b0, rnd[4:0]};
                            eflash[idx[2:0]] <= 0; edet[idx[2:0]] <= 0; eblk[idx[2:0]] <= 0;
                            ed16[idx[2:0]] <= (ntype == 4'd10) ? 4'd0 : rnd[15:12];   // battery: fuse not lit
                            eleft[idx[2:0]] <= rnd[3];
                            ealive[idx[2:0]] <= 1'b1;
                            idx <= idx + 1'b1;
                            spawn_left <= spawn_left - 1'b1;
                        end
                        sub <= 0;
                    end
                end

                // ---------------------------------------------- knights
                PH_PLAYER: begin
                    if (!palive[cur_p] || (cur_p && !two_p)) begin
                        next_obj(5'd1, PH_PBUL);
                    end else case (sub)
                    3'd0: begin
                        // timers, shield and energy regeneration
                        if (pinv[cur_p] != 0) pinv[cur_p] <= pinv[cur_p] - 1'b1;
                        if (pfcd[cur_p] != 0) pfcd[cur_p] <= pfcd[cur_p] - 1'b1;
                        if (pmuz[cur_p] != 0) pmuz[cur_p] <= pmuz[cur_p] - 1'b1;
                        if (preg[cur_p] != 0) preg[cur_p] <= preg[cur_p] - 1'b1;
                        else if (psh[cur_p] < MAX_SH && frame_cnt[4:0] == 5'd0) psh[cur_p] <= psh[cur_p] + 1'b1;
                        if (pen[cur_p] < MAX_EN &&
                            ((cur_f == 3'd2) ? (frame_cnt[1:0] == 2'd0) : (cur_f == 3'd1) ? (frame_cnt[2:0] == 3'd0) : (frame_cnt[3:0] == 4'd0)))
                            pen[cur_p] <= pen[cur_p] + 1'b1;
                        // ---- level up: the outfit follows the team's EXP ----
                        if (ptr[cur_p] != 0) ptr[cur_p] <= ptr[cur_p] - 1'b1;
                        if (new_f != cur_f && palive[cur_p]) begin
                            pform[cur_p] <= new_f;
                            if (new_f > cur_f) begin
                                php[cur_p] <= MAX_HP; pen[cur_p] <= MAX_EN;     // full heal
                                ptr[cur_p]  <= 6'd60;                 // 1 s of glory (and invincibility)
                                flash_t     <= 4'd12;
                                shake_t     <= 4'd8;
                                banner_kind <= 4'd8; banner_arg <= {1'b0, cur_p, new_f}; banner_t <= 8'd150;   // who + new form
                                push_burst(px[cur_p] + 10'd16, py[cur_p] + 10'd16, 2'd2, 4'd7, 4'd15);
                                ev_power    <= 1'b1;
                            end
                        end
                        // weapon swap on a new press
                        pswp[cur_p] <= cur_cmd[6];
                        if (cur_cmd[6] && !pswp[cur_p] && (pslot[cur_p] ? pw0[cur_p] : pw1[cur_p]) != W_NONE)
                            pslot[cur_p] <= ~pslot[cur_p];
                        // dash
                        if (cur_cmd[5] && pdash[cur_p] == 0) pdash[cur_p] <= 5'd26;
                        else if (pdash[cur_p] != 0)          pdash[cur_p] <= pdash[cur_p] - 1'b1;
                        sp = (pdash[cur_p] > 5'd16) ? 3'd6 : 3'd3;
                        vx = cur_cmd[3] ? $signed({2'b0, sp}) : cur_cmd[2] ? -$signed({2'b0, sp}) : 5'sd0;
                        vy = cur_cmd[1] ? $signed({2'b0, sp}) : cur_cmd[0] ? -$signed({2'b0, sp}) : 5'sd0;
                        // Pelt's well pulls the knights in (1 px a frame); its core hurts
                        if (gw_t != 0) begin
                            if (gw_xr > px[cur_p] + 10'd18) vx = vx + 5'sd1; else if (gw_xr + 10'd2 < px[cur_p] + 10'd16) vx = vx - 5'sd1;
                            if (gw_yr > py[cur_p] + 10'd22) vy = vy + 5'sd1; else if (gw_yr + 10'd2 < py[cur_p] + 10'd20) vy = vy - 5'sd1;
                            if (absdiff({1'b0, gw_xr}, {1'b0, px[cur_p]} + 11'd16) < 11'd12 &&
                                absdiff({1'b0, gw_yr}, {1'b0, py[cur_p]} + 11'd20) < 11'd12) begin
                                if (cur_p) hurt1 = 2'd1; else hurt0 = 2'd1;
                            end
                        end
                        // doorway assist: walking at an open doorway slides the knight
                        // sideways (2 px a frame) until he lines up with it
                        if (room_clear) begin
                            // S (bottom, x 288-351): line up at px 304
                            if (door_state[5:4] == 2'd2 && cur_cmd[1] && py[cur_p] >= 10'd392 &&
                                px[cur_p] >= 10'd236 && px[cur_p] <= 10'd372)
                                vx = vx + ((px[cur_p] < 10'd303) ? 5'sd2 : (px[cur_p] > 10'd305) ? -5'sd2 : 5'sd0);
                            // N (the Common Room's back door, x 360-407): line up at px 368
                            if (room_pic == 4'd4 && door_state[1:0] == 2'd2 && cur_cmd[0] && py[cur_p] <= 10'd232 &&
                                px[cur_p] >= 10'd300 && px[cur_p] <= 10'd436)
                                vx = vx + ((px[cur_p] < 10'd367) ? 5'sd2 : (px[cur_p] > 10'd369) ? -5'sd2 : 5'sd0);
                            // E (department hall y 264-311, lecture hall y 312-359)
                            if (door_state[3:2] == 2'd2 && cur_cmd[3] && px[cur_p] >= 10'd556 &&
                                py[cur_p] + 10'd64 >= door_ey + 10'd16 && py[cur_p] <= door_ey + 10'd48)
                                vy = vy + ((py[cur_p] < door_ey - 10'd1) ? 5'sd2 : (py[cur_p] > door_ey + 10'd1) ? -5'sd2 : 5'sd0);
                            // W (department hall y 376-415, lecture hall y 312-359, room 1119 y 392-439)
                            if (door_state[7:6] == 2'd2 && cur_cmd[2] && px[cur_p] <= 10'd56 &&
                                py[cur_p] + 10'd64 >= door_wy + 10'd16 && py[cur_p] <= door_wy + 10'd48)
                                vy = vy + ((py[cur_p] < door_wy - 10'd1) ? 5'sd2 : (py[cur_p] > door_wy + 10'd1) ? -5'sd2 : 5'sd0);
                        end
                        pmove[cur_p] <= |cur_cmd[3:0];
                        cx <= addv(px[cur_p], vx); cy <= py[cur_p]; csz <= 0;
                        tvy <= vy;
                        sub <= 3'd1;
                    end
                    3'd1: begin
                        if (!blocked) px[cur_p] <= cx; else cx <= px[cur_p];
                        cy <= addv(py[cur_p], tvy);
                        sub <= 3'd2;
                    end
                    3'd2: begin
                        if (!blocked) py[cur_p] <= cy;
                        // aim: auto-aim at the nearest target, otherwise where we walk
                        if (auto_aim && any_target_r) begin
                            pdir[cur_p] <= aim_dir;
                            pleft[cur_p] <= (aim_dir > 4'd4 && aim_dir < 4'd12);
                        end else begin
                            pdir[cur_p] <= dir_from_input(cur_cmd[3:0], pdir[cur_p]);
                            if (cur_cmd[2]) pleft[cur_p] <= 1'b1;
                            if (cur_cmd[3]) pleft[cur_p] <= 1'b0;
                        end
                        // fire?
                        if (cur_cmd[4] && pfcd[cur_p] == 0 && cur_w != W_NONE && pen[cur_p] >= cur_cost && ptr[cur_p] == 0) begin
                            pen[cur_p]  <= pen[cur_p] - cur_cost;
                            pfcd[cur_p] <= (cur_f == 3'd2) ? {1'b0, w_cd(cur_w, cur_lv) >> 1} : w_cd(cur_w, cur_lv);
                            pmuz[cur_p] <= 2'd3;
                            ev_shoot    <= 1'b1;
                            sh_en <= 1'b0; sh_own <= cur_p; sh_kind <= cur_w; sh_dmg <= w_dmg(cur_w, cur_lv) + f_dmg(cur_f);
                            sh_x  <= cx + ((cur_w == W_LASER || cur_w == W_FIRE) ? 10'd10 : 10'd12);
                            // from the hero's hands (the chibi holds the weapon low)
                            sh_y  <= (blocked ? py[cur_p] : cy) + ((cur_w == W_LASER || cur_w == W_FIRE) ? 10'd18 : 10'd20);
                            // aim direction used for this shot
                            m3 = 0;
                            case (cur_w)
                                W_SHOTGUN: begin   // 3 / 5 / 5 pellets in a fan
                                    sh_n <= (cur_lv == 0) ? 5'd3 : 5'd5; sh_step <= 4'd1; sh_spd <= 2'd2; sh_life <= 6'd14 + {3'b0, cur_lv, 1'b0};
                                    sh_dir <= ((auto_aim && any_target_r) ? aim_dir : dir_from_input(cur_cmd[3:0], pdir[cur_p]))
                                              - ((cur_lv == 0) ? 4'd1 : 4'd2);
                                end
                                W_SMG: begin       // fast, a little random spread
                                    sh_n <= 5'd1; sh_step <= 0; sh_spd <= 2'd3; sh_life <= 6'd50;
                                    sh_dir <= ((auto_aim && any_target_r) ? aim_dir : dir_from_input(cur_cmd[3:0], pdir[cur_p]))
                                              + ((rnd[1:0] == 2'd0) ? 4'hF : (rnd[1:0] == 2'd1) ? 4'h1 : 4'h0);
                                end
                                W_NOVA: begin      // a ring of magic bolts all around
                                    sh_n <= (cur_lv == 2'd2) ? 5'd16 : 5'd8; sh_step <= (cur_lv == 2'd2) ? 4'd1 : 4'd2;
                                    sh_spd <= 2'd1; sh_life <= 6'd40 + {2'b0, cur_lv, 2'b0};
                                    sh_dir <= frame_cnt[3:0];
                                end
                                default: begin     // pistol, laser, fire staff: one shot
                                    sh_n <= 5'd1; sh_step <= 0; sh_life <= 6'd63;
                                    sh_spd <= (cur_w == W_FIRE) ? 2'd1 : (cur_w == W_LASER) ? 2'd3 : 2'd2;
                                    sh_dir <= (auto_aim && any_target_r) ? aim_dir : dir_from_input(cur_cmd[3:0], pdir[cur_p]);
                                end
                            endcase
                            sub <= 3'd3;
                        end else
                            next_obj(5'd1, PH_PBUL);
                    end
                    default: begin                       // spawn the bullets of this shot
                        if (sh_done) next_obj(5'd1, PH_PBUL);
                        else shot_one;
                    end
                    endcase
                end

                // ---------------------------------------------- player bullets
                PH_PBUL: begin
                    if (!balv[idx] && sub == 3'd0) begin     // (sub 2 = explosion of a bullet that just died)
                        next_obj(NB - 1, PH_ENEMY);
                    end else case (sub)
                    3'd0: begin
                        if (blife[idx] == 6'd1) begin            // shotgun pellets fade out
                            balv[idx] <= 1'b0;
                            next_obj(NB - 1, PH_ENEMY);
                        end else begin
                            if (blife[idx] != 6'd63) blife[idx] <= blife[idx] - 1'b1;
                            nbx <= addq(bxq[idx], velq(ux(bdir[idx]), bspd[idx]));
                            nby <= addq(byq[idx], velq(uy(bdir[idx]), bspd[idx]));
                            cx  <= addq(bxq[idx], velq(ux(bdir[idx]), bspd[idx])) >> 2;
                            cy  <= addq(byq[idx], velq(uy(bdir[idx]), bspd[idx])) >> 2;
                            csz <= (bkind[idx] == W_LASER || bkind[idx] == W_FIRE) ? 2'd3 : 2'd1;
                            sub <= 3'd1;
                        end
                    end
                    3'd1: begin
                        if (bkind[idx] == W_FIRE && (blocked || hit_any || hit_boss)) begin
                            // fireball explodes: area damage to everything nearby
                            balv[idx] <= 1'b0;
                            xp_x <= nb_px + 10'd6; xp_y <= nb_py + 10'd6;
                            xp_dmg <= bdmg[idx] + 4'd3; xp_own <= bown[idx];
                            push_burst(nb_px + 10'd6, nb_py + 10'd6, 2'd1, 4'd2, 4'd10);
                            shake_t <= 4'd6;
                            ev_boom <= 1'b1;
                            kc  <= 0;
                            sub <= 3'd2;
                        end else begin
                            if (blocked) begin
                                balv[idx] <= 1'b0;
                                if (bkind[idx] == W_LASER) push_burst(nb_px + 10'd6, nb_py + 10'd6, 2'd0, 4'd5, 4'd3);
                            end else if (hit_any) begin
                                if (bkind[idx] != W_LASER) balv[idx] <= 1'b0;          // laser pierces
                                if (bkind[idx] != W_LASER || eflash[hit_e] == 0) hurt_enemy(hit_e, {1'b0, bdmg[idx]}, bown[idx]);
                                if (bkind[idx] == W_LASER) begin bxq[idx] <= nbx; byq[idx] <= nby; end
                            end else if (hit_boss) begin
                                if (bkind[idx] != W_LASER) balv[idx] <= 1'b0;
                                if (bkind[idx] != W_LASER || bflash == 0) hurt_boss({1'b0, bdmg[idx]}, bown[idx]);
                                if (bkind[idx] == W_LASER) begin bxq[idx] <= nbx; byq[idx] <= nby; end
                            end else begin
                                bxq[idx] <= nbx; byq[idx] <= nby;
                            end
                            next_obj(NB - 1, PH_ENEMY);
                        end
                    end
                    default: begin                         // explosion: one target per clock
                        if (kc == 4'd8) begin
                            if (balive && bintro == 0 && in_blast) hurt_boss({1'b0, xp_dmg}, xp_own);
                            next_obj(NB - 1, PH_ENEMY);
                        end else begin
                            if (ealive[kc[2:0]] && espawn[kc[2:0]] == 0 && in_blast) hurt_enemy(kc[2:0], {1'b0, xp_dmg}, xp_own);
                            kc <= kc + 1'b1;
                        end
                    end
                    endcase
                end

                // ---------------------------------------------- enemies
                PH_ENEMY: begin
                    if (!ealive[idx[2:0]]) begin
                        next_obj(NE - 1, PH_BOSS);
                    end else if (espawn[idx[2:0]] != 0) begin
                        espawn[idx[2:0]] <= espawn[idx[2:0]] - 1'b1;    // still being summoned
                        next_obj(NE - 1, PH_BOSS);
                    end else case (sub)
                    3'd0: if (etype[idx[2:0]] == 4'd6 && ecd[idx[2:0]] == 0) begin
                        // D flip-flop clock edge: try to appear near the target knight
                        ttx = {1'b0, px[tgt]} + (rnd[0] ? (11'd64 + {5'b0, rnd[6:1]}) : -(11'd64 + {5'b0, rnd[6:1]}));
                        tty = {1'b0, py[tgt]} + (rnd[7] ? (11'd32 + {6'b0, rnd[11:8], 1'b0}) : -(11'd32 + {6'b0, rnd[11:8], 1'b0}));
                        if (ttx[10] || ttx < 11'd24) ttx = 11'd24; else if (ttx > 11'd584) ttx = 11'd584;
                        if (tty[10] || tty < 11'd48) tty = 11'd48; else if (tty > 11'd408) tty = 11'd408;
                        cx <= ttx[9:0]; cy <= tty[9:0]; csz <= 0;
                        sub <= 3'd4;
                    end else begin
                        if (eflash[idx[2:0]] != 0) eflash[idx[2:0]] <= eflash[idx[2:0]] - 1'b1;
                        case (etype[idx[2:0]])
                            4'd0:    sp = (floor_n >= 4'd2 && frame_cnt[0]) ? 3'd2 : 3'd1;   // resistor
                            4'd1:    sp = (frame_cnt[1:0] == 2'd0) ? 3'd1 : 3'd0;            // op-amp
                            4'd2, 4'd5, 4'd8: sp = frame_cnt[0] ? 3'd1 : 3'd0;               // capacitor, NAND, MUX
                            4'd4, 4'd7: sp = (frame_cnt[1:0] == 2'd0) ? 3'd1 : 3'd0;         // Nexys A7, 7-segment
                            4'd6:    sp = 3'd0;                                              // D flip-flop never walks
                            4'd10:   sp = 3'd2;                                              // battery runs
                            4'd11:   sp = (frame_cnt[7] ^ idx[0]) ? {2'b0, frame_cnt[0]} : 3'd0;  // transistor: only when ON
                            default: sp = 3'd2;                                              // LED (diode: below)
                        endcase
                        // chase the target knight
                        vx = (tdx >  11'sd1) ?  $signed({2'b0, sp}) : (tdx < -11'sd1) ? -$signed({2'b0, sp}) : 5'sd0;
                        vy = (tdy >  11'sd1) ?  $signed({2'b0, sp}) : (tdy < -11'sd1) ? -$signed({2'b0, sp}) : 5'sd0;
                        if (etype[idx[2:0]] == 4'd1 &&
                            absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[tgt]}) + absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[tgt]}) < 11'd150) begin
                            vx = -vx; vy = -vy;                    // op-amps keep their distance
                        end
                        if (etype[idx[2:0]] == 4'd3) begin
                            // LEDs flit about: fly in a direction, turn every ~1/3 s
                            if (ecd[idx[2:0]] == 0) begin
                                ed16[idx[2:0]] <= aim16(tdx, tdy) + {{2{rnd[1]}}, rnd[1:0]} + {3'b0, rnd[2]};
                                ecd[idx[2:0]] <= 7'd18 + {3'b0, rnd[6:3]};
                            end else ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                            vx = ux(ed16[idx[2:0]]) >>> 2;
                            vy = uy(ed16[idx[2:0]]) >>> 2;
                        end else if (etype[idx[2:0]] == 4'd9) begin
                            // diode: dash straight along X; between dashes, line up with the target
                            if (ecd[idx[2:0]] != 0) begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                if (ecd[idx[2:0]] == 7'd1) eleft[idx[2:0]] <= (tdx < 0);
                                vx = 5'sd0;
                                vy = (tdy > 11'sd2) ? 5'sd1 : (tdy < -11'sd2) ? -5'sd1 : 5'sd0;
                            end else begin
                                vx = eleft[idx[2:0]] ? -5'sd3 : 5'sd3;
                                vy = 5'sd0;
                            end
                        end else if (etype[idx[2:0]] == 4'd10 && ed16[idx[2:0]] != 0) begin
                            // battery with a lit fuse: stand still and blink, then blow up (below)
                            vx = 5'sd0; vy = 5'sd0;
                            if (frame_cnt[0]) ed16[idx[2:0]] <= ed16[idx[2:0]] - 1'b1;
                            eflash[idx[2:0]] <= frame_cnt[2] ? 3'd2 : 3'd0;
                        end else if (etype[idx[2:0]] == 4'd6) begin
                            vx = 5'sd0; vy = 5'sd0;
                        end else if (edet[idx[2:0]] != 0) begin
                            // wall following: keep pushing on one axis, slide on the other
                            if (sp == 3'd0) sp = 3'd1;
                            case (edir[idx[2:0]])
                                2'd0:    vy = -$signed({2'b0, sp});
                                2'd1:    vy =  $signed({2'b0, sp});
                                2'd2:    vx = -$signed({2'b0, sp});
                                default: vx =  $signed({2'b0, sp});
                            endcase
                            edet[idx[2:0]] <= edet[idx[2:0]] - 1'b1;
                        end
                        if (vx < 0) eleft[idx[2:0]] <= 1'b1; else if (vx > 0) eleft[idx[2:0]] <= 1'b0;
                        cx <= addv(ex[idx[2:0]], vx); cy <= ey[idx[2:0]]; csz <= 0;
                        tvy <= vy;
                        sub <= 3'd1;
                    end
                    3'd1: begin
                        xblk   <= blocked && (cx != ex[idx[2:0]]);
                        xmoved <= !blocked && (cx != ex[idx[2:0]]);
                        if (!blocked) ex[idx[2:0]] <= cx; else cx <= ex[idx[2:0]];
                        cy  <= addv(ey[idx[2:0]], tvy);
                        sub <= 3'd2;
                    end
                    3'd2: begin
                        if (!blocked) ey[idx[2:0]] <= cy;
                        // LEDs bounce off walls
                        if (etype[idx[2:0]] == 4'd3 && (xblk || blocked)) ecd[idx[2:0]] <= 0;
                        // diodes turn round at a wall, pause and line up again
                        if (etype[idx[2:0]] == 4'd9 && xblk) begin
                            ecd[idx[2:0]] <= 7'd18; eleft[idx[2:0]] <= !eleft[idx[2:0]];
                        end
                        // stuck behind crates? follow the wall (not LEDs, diodes or D flip-flops)
                        if (etype[idx[2:0]] != 4'd3 && etype[idx[2:0]] != 4'd9 && etype[idx[2:0]] != 4'd6) begin
                            if (xblk || (blocked && cy != ey[idx[2:0]]))
                                eblk[idx[2:0]] <= (eblk[idx[2:0]] == 6'd63) ? 6'd63 : eblk[idx[2:0]] + 1'b1;
                            else
                                eblk[idx[2:0]] <= 0;
                            if (edet[idx[2:0]] == 0) begin
                                if ((!xmoved && (blocked || cy == ey[idx[2:0]]) && (xblk || (blocked && cy != ey[idx[2:0]]))) ||
                                    eblk[idx[2:0]] >= 6'd40) begin
                                    eblk[idx[2:0]] <= 0;
                                    edet[idx[2:0]] <= 8'd160 + {2'b0, rnd[5:0]};
                                    if (xblk) edir[idx[2:0]] <= {1'b0, (tdy == 0) ? rnd[5] : !tdy[10]};
                                    else      edir[idx[2:0]] <= {1'b1, (tdx == 0) ? rnd[5] : !tdx[10]};
                                end
                            end else if (!edir[idx[2:0]][1] && xmoved)
                                edet[idx[2:0]] <= 0;                       // got past in X
                            else if (edir[idx[2:0]][1] && !blocked && cy != ey[idx[2:0]])
                                edet[idx[2:0]] <= 0;                       // got past in Y
                            else if (!edir[idx[2:0]][1] ? (blocked && cy != ey[idx[2:0]]) : xblk) begin
                                edir[idx[2:0]] <= edir[idx[2:0]] ^ 2'b01;  // dead end: turn around
                                edet[idx[2:0]] <= 8'd220;                  // with a fresh time budget
                            end
                        end
                        // touching a knight hurts (capacitors and boards hit harder)
                        if (touch0) hurt0 = (etype[idx[2:0]] == 4'd2 || etype[idx[2:0]] == 4'd4) ? 2'd2 : 2'd1;
                        if (touch1) hurt1 = (etype[idx[2:0]] == 4'd2 || etype[idx[2:0]] == 4'd4) ? 2'd2 : 2'd1;
                        // battery: light the fuse next to a knight; blow up when it runs out
                        if (etype[idx[2:0]] == 4'd10) begin
                            if (ed16[idx[2:0]] == 0 &&
                                absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[tgt]}) + absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[tgt]}) < 11'd52)
                                ed16[idx[2:0]] <= 4'd15;                   // ~1/2 s fuse
                            else if (ed16[idx[2:0]] == 4'd1) begin
                                ealive[idx[2:0]] <= 1'b0;                  // no EXP: it blew itself up
                                push_burst(ex[idx[2:0]] + 10'd16, ey[idx[2:0]] + 10'd16, 2'd2, 4'd9, 4'd15);
                                shake_t <= 4'd8; ev_boom <= 1'b1;
                                if (palive[0] && absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[0]}) + absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[0]}) < 11'd64)
                                    hurt0 = 2'd2;
                                if (two_p && palive[1] && absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[1]}) + absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[1]}) < 11'd64)
                                    hurt1 = 2'd2;
                            end
                        end
                        // ranged attacks
                        sh_en <= 1'b1; sh_big <= 1'b0; sh_pz <= 3'd0;
                        sh_x  <= ex[idx[2:0]] + 10'd12; sh_y <= ey[idx[2:0]] + 10'd12;
                        if (etype[idx[2:0]] == 4'd1) begin                 // op-amp: aimed shot (3-way later)
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n    <= (floor_n >= 4'd2) ? 5'd3 : 5'd1;
                                sh_dir  <= aim16(tdx, tdy) - ((floor_n >= 4'd2) ? 4'd1 : 4'd0);
                                sh_step <= 4'd1; sh_spd <= 2'd1;
                                ecd[idx[2:0]] <= (hard ? 7'd60 : 7'd80) - {2'b0, floor_n[2:0], 2'b0} + {2'b0, rnd[4:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd4) begin        // Nexys A7: 3-way spread, always
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n    <= 5'd3;
                                sh_dir  <= aim16(tdx, tdy) - 4'd1;
                                sh_step <= 4'd1; sh_spd <= 2'd1;
                                ecd[idx[2:0]] <= (hard ? 7'd80 : 7'd100) + {2'b0, rnd[4:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd5) begin        // NAND gate: 2 bullets at once, in a V
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n    <= 5'd2;
                                sh_dir  <= aim16(tdx, tdy) - 4'd1;
                                sh_step <= 4'd2; sh_spd <= 2'd1;
                                ecd[idx[2:0]] <= (hard ? 7'd56 : 7'd70) + {2'b0, rnd[4:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd6) begin        // D flip-flop: one shot after it lands
                            if (ecd[idx[2:0]] == 7'd70) begin
                                sh_n    <= 5'd1;
                                sh_dir  <= aim16(tdx, tdy);
                                sh_step <= 4'd0; sh_spd <= 2'd1;
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                sub <= 3'd3;
                            end else begin
                                if (ecd[idx[2:0]] != 0) ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd7) begin        // 7-segment: 3, 2, 1, 5-way burst
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n    <= 5'd5;
                                sh_dir  <= aim16(tdx, tdy) - 4'd2;
                                sh_step <= 4'd1; sh_spd <= 2'd1;
                                ecd[idx[2:0]] <= (hard ? 7'd72 : 7'd90) + {2'b0, rnd[4:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd8) begin        // MUX: big bullet, direction steps 0-1-2-3
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n    <= 5'd1; sh_big <= 1'b1;
                                sh_dir  <= {ed16[idx[2:0]][1:0], 2'b00};
                                sh_step <= 4'd0; sh_spd <= 2'd1;
                                ed16[idx[2:0]] <= ed16[idx[2:0]] + 1'b1;
                                ecd[idx[2:0]] <= 7'd30 + {3'b0, rnd[3:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd11 && (frame_cnt[7] ^ idx[0])) begin   // transistor ON: aimed shots
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n    <= 5'd1;
                                sh_dir  <= aim16(tdx, tdy);
                                sh_step <= 4'd0; sh_spd <= 2'd1;
                                ecd[idx[2:0]] <= 7'd40 + {3'b0, rnd[3:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else if (etype[idx[2:0]] == 4'd2 && floor_n >= 4'd2) begin   // capacitor: discharges a ring of 8
                            if (ecd[idx[2:0]] == 0) begin
                                sh_n <= 5'd8; sh_dir <= frame_cnt[3:0]; sh_step <= 4'd2; sh_spd <= 2'd0;
                                ecd[idx[2:0]] <= 7'd120 + {2'b0, rnd[4:0]};
                                sub <= 3'd3;
                            end else begin
                                ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                                next_obj(NE - 1, PH_BOSS);
                            end
                        end else
                            next_obj(NE - 1, PH_BOSS);
                    end
                    3'd4: begin                                            // D flip-flop: land if the spot is free
                        if (!blocked) begin
                            ex[idx[2:0]] <= cx; ey[idx[2:0]] <= cy;
                            eflash[idx[2:0]] <= 3'd5;
                            ecd[idx[2:0]] <= 7'd90 + {2'b0, rnd[4:0]};
                        end
                        next_obj(NE - 1, PH_BOSS);
                    end
                    default: begin
                        if (sh_done) next_obj(NE - 1, PH_BOSS);
                        else shot_one;
                    end
                    endcase
                end

                // ---------------------------------------------- boss
                PH_BOSS: begin
                    if (!balive) begin
                        ph <= PH_EBUL; idx <= 0; sub <= 0;
                    end else if (bintro != 0) begin
                        bintro <= bintro - 1'b1;
                        if (bintro == 7'd1) begin shake_t <= 4'd10; ev_boom <= 1'b1; end
                        ph <= PH_EBUL; idx <= 0; sub <= 0;
                    end else case (sub)
                    3'd0: begin
                        if (bflash != 0) bflash <= bflash - 1'b1;
                        // Pelt: the well runs out; crush marks slam when their time is up
                        if (gw_t != 0) gw_t <= gw_t - 1'b1;
                        for (i = 0; i < 4; i = i + 1) if (gc_t[i] != 0) begin
                            gc_t[i] <= gc_t[i] - 1'b1;
                            if (gc_t[i] == 6'd1) begin
                                shake_t <= 4'd6; ev_boom <= 1'b1;
                                if (palive[0] && absdiff({1'b0, gc_xr[i]}, {1'b0, px[0]} + 11'd16) < 11'd26 &&
                                                 absdiff({1'b0, gc_yr[i]}, {1'b0, py[0]} + 11'd22) < 11'd22) hurt0 = 2'd2;
                                if (two_p && palive[1] && absdiff({1'b0, gc_xr[i]}, {1'b0, px[1]} + 11'd16) < 11'd26 &&
                                                 absdiff({1'b0, gc_yr[i]}, {1'b0, py[1]} + 11'd22) < 11'd22) hurt1 = 2'd2;
                            end
                        end
                        sp = (boss_k == 2'd0) ? ((frame_cnt[1:0] == 2'd0) ? 3'd1 : 3'd0)    // the Hydra: heavy and slow
                                              : (frame_cnt[0] ? 3'd1 : 3'd0);
                        vx = (bdx > 11'sd40) ? $signed({2'b0, sp}) : (bdx < -11'sd40) ? -$signed({2'b0, sp}) : 5'sd0;
                        vy = (bdy > 11'sd80) ? $signed({2'b0, sp}) : (bdy < -11'sd20) ? -$signed({2'b0, sp}) : 5'sd0;
                        cx <= addv(bx_b, vx); cy <= by_b; csz <= 2'd2;
                        tvy <= vy;
                        sub <= 3'd1;
                    end
                    3'd1: begin
                        if (!blocked) bx_b <= cx; else cx <= bx_b;
                        cy  <= addv(by_b, tvy);
                        sub <= 3'd2;
                    end
                    3'd2: begin
                        if (!blocked && !(boss_k == 2'd0 && cy < 10'd140)) by_b <= cy;   // Hydra: heads stay below the HUD
                        if (btouch0) hurt0 = 2'd2;
                        if (btouch1) hurt1 = 2'd2;
                        sh_en <= 1'b1; sh_x <= bx_b + 10'd26; sh_y <= by_b + 10'd26; sh_pz <= 3'd0;
                        if (btim != 0) begin
                            btim <= btim - 1'b1;
                            ph <= PH_EBUL; idx <= 0; sub <= 0;
                        end else if (boss_k == 2'd2) begin
                            // ---- Pelt ----
                            case (bpat)
                            2'd0: begin        // void orbs: 3 big dark orbs that bounce off the walls
                                sh_n <= 5'd3; sh_dir <= aim16(bdx, bdy) - 4'd1; sh_step <= 4'd1; sh_spd <= 2'd0;
                                sh_big <= 1'b1; sh_pz <= 3'd4;
                                btim <= (bhp < {1'b0, bmax[7:1]}) ? 8'd34 : 8'd48;
                                if (bcnt == 6'd2) begin bpat <= 2'd1; bcnt <= 0; btim <= 8'd40; end else bcnt <= bcnt + 1'b1;
                            end
                            2'd1: begin        // gravity well near the target knight: pulls for 3 s
                                gtx = {1'b0, px[tgt]} + 11'd16 + (rnd[0] ? {5'b0, rnd[6:1]} : -{5'b0, rnd[6:1]});
                                gty = {1'b0, py[tgt]} + 11'd20 + (rnd[7] ? {6'b0, rnd[12:8]} : -{6'b0, rnd[12:8]});
                                if (gtx[10] || gtx < 11'd60) gtx = 11'd60; else if (gtx > 11'd580) gtx = 11'd580;
                                if (gty[10] || gty < 11'd130) gty = 11'd130; else if (gty > 11'd420) gty = 11'd420;
                                gw_xr <= gtx[9:0]; gw_yr <= gty[9:0];
                                gw_t  <= (bhp < {1'b0, bmax[7:1]}) ? 8'd210 : 8'd180;
                                ev_boom <= 1'b1;
                                sh_n <= 5'd0;
                                bpat <= 2'd2; bcnt <= 0; btim <= 8'd150;
                            end
                            default: begin     // gravity crush: a mark under each knight (and a stray one), slam 0.8 s later
                                gc_xr[0] <= px[0] + 10'd16; gc_yr[0] <= py[0] + 10'd22; gc_t[0] <= 6'd48;
                                if (two_p && palive[1]) begin gc_xr[1] <= px[1] + 10'd16; gc_yr[1] <= py[1] + 10'd22; gc_t[1] <= 6'd48; end
                                gc_xr[2] <= 10'd120 + {1'b0, rnd[8:0]} - {2'b0, rnd[8:1]}; gc_yr[2] <= 10'd200 + {2'b0, rnd[15:9], 1'b0}; gc_t[2] <= 6'd48;
                                sh_n <= 5'd0;
                                btim <= 8'd62;
                                if (bcnt == ((bhp < {1'b0, bmax[7:1]}) ? 6'd3 : 6'd2)) begin bpat <= 2'd0; bcnt <= 0; btim <= 8'd50; end
                                else bcnt <= bcnt + 1'b1;
                            end
                            endcase
                            sub <= 3'd3;
                        end else if (boss_k == 2'd1) begin
                            // ---- The Ping ----
                            case (bpat)
                            2'd0: begin        // pizza toss: fan of 3 slices, 4 throws
                                sh_n <= 5'd3; sh_dir <= aim16(bdx, bdy) - 4'd1; sh_step <= 4'd1; sh_spd <= 2'd1;
                                sh_big <= 1'b0; sh_pz <= 3'd1;
                                btim <= (bhp < {1'b0, bmax[7:1]}) ? 8'd18 : 8'd26;
                                if (bcnt == 6'd3) begin bpat <= 2'd1; bcnt <= 0; btim <= 8'd30; end else bcnt <= bcnt + 1'b1;
                            end
                            2'd1: begin        // a whole pizza that splits into 8 slices
                                sh_n <= 5'd1; sh_dir <= aim16(bdx, bdy); sh_step <= 4'd0; sh_spd <= 2'd0;
                                sh_big <= 1'b1; sh_pz <= 3'd2;
                                btim <= (bhp < {1'b0, bmax[7:1]}) ? 8'd40 : 8'd55;
                                if (bcnt == 6'd2) begin bpat <= 2'd2; bcnt <= 0; btim <= 8'd40; end else bcnt <= bcnt + 1'b1;
                            end
                            default: begin     // ground slam: ring of 16 rocks, the screen shakes
                                sh_n <= 5'd16; sh_dir <= bang; sh_step <= 4'd1; sh_spd <= 2'd0;
                                sh_big <= 1'b0; sh_pz <= 3'd3;
                                bang <= bang + 1'b1; shake_t <= 4'd8; ev_boom <= 1'b1;
                                btim <= 8'd30;
                                if (bcnt == ((bhp < {1'b0, bmax[7:1]}) ? 6'd2 : 6'd1)) begin bpat <= 2'd0; bcnt <= 0; btim <= 8'd40; end
                                else bcnt <= bcnt + 1'b1;
                            end
                            endcase
                            sub <= 3'd3;
                        end else begin
                            // ---- The CPE Hydra: every volley comes out of the next head ----
                            sh_x <= hh_sx; sh_y <= hh_sy;
                            hhead <= (hhead == 2'd2) ? 2'd0 : hhead + 2'd1;
                            case (bpat)
                            2'd0: begin        // ring of 16 big orbs
                                sh_n <= 5'd16; sh_dir <= bang; sh_step <= 4'd1; sh_spd <= 2'd0; sh_big <= 1'b1;
                                bang <= bang + 1'b1;
                                btim <= (bhp < {1'b0, bmax[7:1]}) ? 8'd40 : 8'd60;
                                if (bcnt == 6'd2) begin bpat <= 2'd1; bcnt <= 0; end else bcnt <= bcnt + 1'b1;
                            end
                            2'd1: begin        // spinning double spiral
                                sh_n <= 5'd2; sh_dir <= bang; sh_step <= 4'd8; sh_spd <= 2'd1; sh_big <= 1'b0;
                                bang <= bang + 1'b1;
                                btim <= (bhp < {1'b0, bmax[7:1]}) ? 8'd2 : 8'd4;
                                if (bcnt == 6'd47) begin bpat <= 2'd2; bcnt <= 0; btim <= 8'd30; end else bcnt <= bcnt + 1'b1;
                            end
                            default: begin     // aimed fan of 5
                                sh_n <= 5'd5; sh_dir <= aim16(hbdx, hbdy) - 4'd2; sh_step <= 4'd1; sh_spd <= 2'd1; sh_big <= 1'b0;
                                btim <= 8'd22;
                                if (bcnt == 6'd4) begin bpat <= 2'd0; bcnt <= 0; btim <= 8'd40; end else bcnt <= bcnt + 1'b1;
                            end
                            endcase
                            sub <= 3'd3;
                        end
                    end
                    default: begin
                        if (sh_done) begin ph <= PH_EBUL; idx <= 0; sub <= 0; end
                        else shot_one;
                    end
                    endcase
                end

                // ---------------------------------------------- enemy bullets
                PH_EBUL: begin
                    if (sub >= 3'd3) begin
                        // releasing the slices of a whole pizza that just split
                        if (sh_done) next_obj(NK - 1, PH_ITEM);
                        else shot_one;
                    end else if (!kalv[idx]) begin
                        next_obj(NK - 1, PH_ITEM);
                    end else if (sub == 0) begin
                        nbx <= addq(kxq[idx], velk(ux(kdir[idx]), kspd[idx]));
                        nby <= addq(kyq[idx], velk(uy(kdir[idx]), kspd[idx]));
                        cx  <= addq(kxq[idx], velk(ux(kdir[idx]), kspd[idx])) >> 2;
                        cy  <= addq(kyq[idx], velk(uy(kdir[idx]), kspd[idx])) >> 2;
                        csz <= kbig[idx] ? 2'd3 : 2'd1;
                        sub <= 3'd1;
                    end else if (sub == 3'd1) begin
                        if (kpz[idx] == 3'd4 && blocked && kt[idx] != 0) begin
                            // a void orb bounces off the arena walls (3 times)
                            if (cx < 10'd20 || cx > 10'd612) kdir[idx] <= 4'd8 - kdir[idx];
                            if (cy < 10'd92 || cy > 10'd452) kdir[idx] <= 4'd0 - kdir[idx];
                            kt[idx] <= kt[idx] - 1'b1;
                            next_obj(NK - 1, PH_ITEM);
                        end else if (kpz[idx] == 3'd2 && (blocked || kt[idx] == 0)) begin
                            // a whole pizza splits into 8 slices (in flight, or when it hits a wall)
                            kalv[idx] <= 1'b0;
                            sh_en <= 1'b1; sh_x <= kxq[idx][11:2] + 10'd2; sh_y <= kyq[idx][11:2] + 10'd2;
                            sh_n <= 5'd8; sh_dir <= {3'b0, frame_cnt[0]}; sh_step <= 4'd2; sh_spd <= 2'd1;
                            sh_big <= 1'b0; sh_pz <= 3'd1;
                            sub <= 3'd3;
                        end else begin
                            if (blocked) kalv[idx] <= 1'b0;
                            else if (shot0 || shot1) begin
                                kalv[idx] <= 1'b0;
                                if (shot0) hurt0 = 2'd1;
                                if (shot1) hurt1 = 2'd1;
                            end else begin
                                kxq[idx] <= nbx; kyq[idx] <= nby;
                            end
                            if (kpz[idx] == 3'd2 && kt[idx] != 0) kt[idx] <= kt[idx] - 1'b1;
                            next_obj(NK - 1, PH_ITEM);
                        end
                    end
                end

                // ---------------------------------------------- items
                PH_ITEM: begin
                    if (!ialv[ci]) begin
                        next_obj(NI - 1, PH_FX);
                    end else begin
                        if (ilock[ci] != 0) ilock[ci] <= ilock[ci] - 1'b1;
                        case (itype[ci])
                        IT_ORB, IT_HEART: begin
                            if (ipick && ilock[ci] == 0) begin
                                ialv[ci] <= 1'b0;
                                if (itype[ci] == IT_ORB)
                                    pen[ipp] <= (pen[ipp] > MAX_EN - 8'd12) ? MAX_EN : pen[ipp] + 8'd12;
                                else begin
                                    if (php[ipp] < MAX_HP) php[ipp] <= php[ipp] + 1'b1;
                                    push_burst(icx[9:0], icy[9:0], 2'd3, 4'd3, 4'd4);
                                end
                            end else if (mdist < 11'd140) begin
                                // magnet: fly toward the nearest knight
                                if (ix[ci] + 10'd4 < mtx) ix[ci] <= ix[ci] + 10'd4; else if (ix[ci] > mtx + 10'd4) ix[ci] <= ix[ci] - 10'd4;
                                if (iy[ci] + 10'd4 < mty) iy[ci] <= iy[ci] + 10'd4; else if (iy[ci] > mty + 10'd4) iy[ci] <= iy[ci] - 10'd4;
                            end
                        end
                        IT_CHEST: if (ipick && room_clear) begin
                            itype[ci] <= IT_CHEST_OPEN;
                            if (has_i) begin
                                // a random weapon, sometimes already at level 2
                                m3 = rnd[2:0];
                                ix[free_i] <= ix[ci]; iy[free_i] <= iy[ci] + 10'd40;
                                itype[free_i] <= IT_WEAPON;
                                idata[free_i] <= {(rnd[5:4] == 2'd3) ? 2'd1 : 2'd0,
                                                  (m3 == 3'd0 || m3 == 3'd6) ? W_SHOTGUN : (m3 == 3'd7) ? W_LASER : m3[2:0]};
                                ilock[free_i] <= 7'd30; ialv[free_i] <= 1'b1;
                            end
                            push_burst(ix[ci] + 10'd16, iy[ci] + 10'd16, 2'd2, 4'd1, 4'd12);
                            flash_t <= 4'd4;
                            ev_open <= 1'b1;
                        end
                        IT_WEAPON: if (ipick && ilock[ci] == 0) pick_weapon(ipp);
                        IT_SHRINE: if (ipick) begin
                            itype[ci] <= IT_SHRINE_USED;
                            php[ipp] <= MAX_HP; psh[ipp] <= MAX_SH; pen[ipp] <= MAX_EN;
                            push_burst(ix[ci] + 10'd16, iy[ci] + 10'd16, 2'd2, 4'd5, 4'd12);
                            flash_t <= 4'd5; ev_power <= 1'b1;
                        end
                        IT_PORTAL: if (ipick) next_floor_req <= 1'b1;
                        default: ;
                        endcase
                        next_obj(NI - 1, PH_FX);
                    end
                end

                // ---------------------------------------------- particles
                PH_FX: begin
                    if (falv[idx[3:0]]) begin
                        if (flife[idx[3:0]] <= 5'd1) falv[idx[3:0]] <= 1'b0;
                        else flife[idx[3:0]] <= flife[idx[3:0]] - 1'b1;
                        fx[idx[3:0]] <= addv(fx[idx[3:0]], {fvx[idx[3:0]][3], fvx[idx[3:0]]});
                        fy[idx[3:0]] <= addv(fy[idx[3:0]], {fvy[idx[3:0]][3], fvy[idx[3:0]]});
                    end
                    if (idx == NF - 1) begin idx <= 0; ph <= PH_FXB; sub <= 0; end
                    else idx <= idx + 1'b1;
                end
                PH_FXB: begin                    // turn queued bursts into particles
                    if (cb_n == 0) begin
                        if (fq_cnt != 0 && has_f) begin
                            fq_pop = 1'b1;
                            cb_x <= fq_x[fq_rp]; cb_y <= fq_y[fq_rp]; cb_col <= fq_col[fq_rp];
                            cb_n <= fq_n[fq_rp]; cb_wait <= 0;
                            if (fq_kind[fq_rp] != 2'd0) begin
                                // rings: explosion / power-up / heal
                                fx[free_f] <= fq_x[fq_rp]; fy[free_f] <= fq_y[fq_rp];
                                fvx[free_f] <= 0; fvy[free_f] <= 0;
                                fkind[free_f] <= (fq_kind[fq_rp] == 2'd2) ? 2'd2 : 2'd1;
                                flife[free_f] <= (fq_kind[fq_rp] == 2'd2) ? 5'd24 : 5'd14;
                                fcol[free_f] <= fq_col[fq_rp]; falv[free_f] <= 1'b1;
                            end
                        end else begin
                            ph <= PH_ROOM; sub <= 0; idx <= 0;
                        end
                    end else begin
                        // one spark every 4 clocks so the LFSR gives fresh directions
                        cb_wait <= cb_wait + 1'b1;
                        if (cb_wait == 2'd3) begin
                            if (has_f) begin
                                fx[free_f] <= cb_x; fy[free_f] <= cb_y;
                                fvx[free_f] <= {rnd[2], rnd[2:0]} + {3'b0, rnd[2]};   // -4..+4
                                fvy[free_f] <= {rnd[6], rnd[6:4]} + {3'b0, rnd[6]};
                                fkind[free_f] <= 2'd0;
                                flife[free_f] <= 5'd8 + {2'b0, rnd[9:7]};
                                fcol[free_f] <= cb_col; falv[free_f] <= 1'b1;
                            end
                            cb_n <= cb_n - 1'b1;
                        end
                    end
                end

                // ---------------------------------------------- room logic
                PH_ROOM: begin
                    if (sub == 0) begin
                        sub <= 3'd1;
                        // co-op revive: stand next to a fallen partner for 2 seconds (120 frames)
                        // and he gets up with half his HP
                        for (i = 0; i < 2; i = i + 1)
                            if (two_p && !palive[i] && palive[1-i] &&
                                absdiff({1'b0, px[i]}, {1'b0, px[1-i]}) < 11'd40 &&
                                absdiff({1'b0, py[i]}, {1'b0, py[1-i]}) < 11'd40) begin
                                if (prev[i] == 7'd119) begin
                                    palive[i] <= 1'b1; php[i] <= MAX_HP >> 1; pinv[i] <= 6'd60;
                                    prev[i] <= 7'd0; ev_power <= 1'b1;
                                end else
                                    prev[i] <= prev[i] + 1'b1;
                            end else
                                prev[i] <= 7'd0;
                        if (!palive[0] && (!two_p || !palive[1])) begin
                            state <= ST_OVER; ev_over <= 1'b1; ph <= PH_IDLE;
                        end else if (next_floor_req) begin
                            // portal: next floor, back to room 1
                            next_floor_req <= 1'b0;
                            floor_n <= (floor_n == 4'd9) ? 4'd9 : floor_n + 1'b1;
                            for (i = 0; i < 2; i = i + 1)
                                if (two_p && !palive[i]) begin palive[i] <= 1'b1; php[i] <= 3'd2; end
                            enter_room(RT_BATTLE, 2'd1, 3'd1);
                            flash_t <= 4'd8;
                            ev_power <= 1'b1;
                            ph <= PH_IDLE;
                        end else if (room_type == RT_BOSS && !balive && !room_clear) begin
                            // boss defeated: treasure and the portal to the next floor
                            room_clear <= 1'b1; pend_chest <= 1'b1; pend_portal <= 1'b1;
                            banner_kind <= 4'd7; banner_t <= 8'd150;
                            ev_clear <= 1'b1;
                        end else if (room_type == RT_BATTLE && !room_clear && !any_enemy_alive && spawn_left == 0) begin
                            if (waves_left != 0) begin
                                // next wave
                                waves_left  <= waves_left - 1'b1;
                                wave_n      = 4'd3 + floor_n + {3'b0, hard} + {2'b0, room_idx[2:1]};
                                spawn_left  <= (wave_n > 4'd8) ? 4'd8 : wave_n;
                                spawn_tries <= 0;
                            end else begin
                                // room cleared: open the exits, maybe a treasure chest
                                room_clear <= 1'b1;
                                for (i = 0; i < 4; i = i + 1)
                                    if (door_state[2*i +: 2] == 2'd1) door_state[2*i +: 2] <= 2'd2;
                                if (rnd[1:0] == 2'd0 || rnd[1:0] == 2'd1) pend_chest <= 1'b1;
                                add_pts = add_pts + 6'd5;
                                banner_kind <= 4'd6; banner_t <= 8'd90;
                                ev_clear <= 1'b1;
                            end
                        end else if (room_clear) begin
                            // walking out through an open door -> next room
                            go_v = 1'b0; go_side = 2'd0;
                            for (i = 0; i < 2; i = i + 1)
                                if (palive[i] && (i == 0 || two_p) && !go_v) begin
                                    // (the Common Room's back door is in the picture's back wall, higher up the room)
                                    if (door_state[1:0] == 2'd2 && py[i] <= ((room_pic == 4'd4) ? 10'd150 : 10'd30)) begin go_v = 1'b1; go_side = 2'd0; end
                                    else if (door_state[3:2] == 2'd2 && px[i] >= 10'd610) begin go_v = 1'b1; go_side = 2'd1; end
                                    else if (door_state[5:4] == 2'd2 && py[i] >= 10'd438) begin go_v = 1'b1; go_side = 2'd2; end
                                    else if (door_state[7:6] == 2'd2 && px[i] <= 10'd2)   begin go_v = 1'b1; go_side = 2'd3; end
                                end
                            if (go_v) begin
                                enter_room(door_dest[2*go_side +: 2], go_side, room_idx + 1'b1);
                                // a fallen partner returns in the next room
                                if (two_p && !palive[0]) begin palive[0] <= 1'b1; php[0] <= 3'd2; end
                                if (two_p && !palive[1]) begin palive[1] <= 1'b1; php[1] <= 3'd2; end
                            end
                        end
                    end else begin
                        // place waiting room objects (one per clock)
                        if (pend_shrine && has_i) begin
                            pend_shrine <= 1'b0;
                            // on open floor, never on furniture: Common Room by the sofa, room 1114 in front of
                            // the tables, computer lab in the aisle right of the middle desks
                            ix[free_i] <= (room_pic == 4'd4) ? 10'd150 : (room_pic == 4'd8) ? 10'd344 : 10'd304;
                            iy[free_i] <= (room_pic == 4'd4) ? 10'd396 : (room_pic == 4'd7) ? 10'd344 :
                                          (room_pic == 4'd8) ? 10'd312 : 10'd224;
                            itype[free_i] <= IT_SHRINE;
                            idata[free_i] <= 0; ilock[free_i] <= 0; ialv[free_i] <= 1'b1;
                        end else if (pend_chest && has_i) begin
                            pend_chest <= 1'b0;
                            // on open floor (the weapon drops 40 px below it): Common Room right corner,
                            // room 1114 in front of the right tables, computer lab in the aisle
                            ix[free_i] <= chest_x;
                            iy[free_i] <= chest_y;
                            itype[free_i] <= IT_CHEST; idata[free_i] <= 0; ilock[free_i] <= 0; ialv[free_i] <= 1'b1;
                            push_burst(chest_x + 10'd16, chest_y + 10'd16, 2'd3, 4'd1, 4'd6);
                        end else if (pend_portal && has_i) begin
                            pend_portal <= 1'b0;
                            // in open floor of each room: department hall middle, lecture hall aisle, room 1119 top strip,
                            // Common Room in front of the table
                            ix[free_i] <= 10'd304;
                            iy[free_i] <= (room_pic == 3'd1) ? 10'd240 : (room_pic == 3'd3) ? 10'd120 :
                                          (room_pic == 3'd4) ? 10'd400 : (room_pic == 3'd5) ? 10'd232 : 10'd150;
                            itype[free_i] <= IT_PORTAL;
                            idata[free_i] <= 0; ilock[free_i] <= 0; ialv[free_i] <= 1'b1;
                        end else
                            ph <= PH_IDLE;
                    end
                end

                default: ;   // PH_IDLE
                endcase
            end

            // ==========================================================
            // damage to the knights: shield first, then hearts
            // ==========================================================
            if (hurt0 != 0 && hurtable0) begin
                pinv[0] <= 6'd40; preg[0] <= 8'd150; shake_t <= 4'd5; ev_hurt <= 1'b1;
                if (psh[0] >= {1'b0, hurt0}) psh[0] <= psh[0] - {1'b0, hurt0};
                else begin
                    psh[0] <= 0;
                    if (php[0] <= {1'b0, hurt0} - psh[0]) begin php[0] <= 0; palive[0] <= 1'b0; end
                    else php[0] <= php[0] - ({1'b0, hurt0} - psh[0]);
                end
            end
            if (hurt1 != 0 && hurtable1) begin
                pinv[1] <= 6'd40; preg[1] <= 8'd150; shake_t <= 4'd5; ev_hurt <= 1'b1;
                if (psh[1] >= {1'b0, hurt1}) psh[1] <= psh[1] - {1'b0, hurt1};
                else begin
                    psh[1] <= 0;
                    if (php[1] <= {1'b0, hurt1} - psh[1]) begin php[1] <= 0; palive[1] <= 1'b0; end
                    else php[1] <= php[1] - ({1'b0, hurt1} - psh[1]);
                end
            end

            // ==========================================================
            // burst queue: push (from this clock) and pop (PH_FXB)
            // ==========================================================
            if (bp_v && (fq_cnt != 3'd4 || fq_pop)) begin
                fq_x[fq_wp] <= bp_x; fq_y[fq_wp] <= bp_y; fq_kind[fq_wp] <= bp_kind;
                fq_col[fq_wp] <= bp_col; fq_n[fq_wp] <= bp_n;
                fq_wp <= fq_wp + 1'b1;
            end
            if (fq_pop) fq_rp <= fq_rp + 1'b1;
            fq_cnt <= fq_cnt + ((bp_v && (fq_cnt != 3'd4 || fq_pop)) ? 3'd1 : 3'd0) - (fq_pop ? 3'd1 : 3'd0);

            // ==========================================================
            // score: add the pending points one per clock (BCD)
            // ==========================================================
            // (a new game starts from 0: these come last, so they must not undo that reset)
            if (frame_tick && state == ST_TITLE && start_edge) begin
                pend <= 0; exp_p0 <= 0; exp_p1 <= 0;
            end else begin
                if (pend != 0) begin
                    score <= bcd_inc(score);
                    pend  <= pend - 1'b1 + add_pts;
                end else
                    pend  <= add_pts;
                exp_p0 <= ({1'b0, exp_p0} + add_xp0 > 9'd255) ? 8'd255 : exp_p0 + add_xp0;
                exp_p1 <= ({1'b0, exp_p1} + add_xp1 > 9'd255) ? 8'd255 : exp_p1 + add_xp1;
            end
        end
    end

    // =====================================================================
    // Flatten the arrays for the renderer
    // =====================================================================
    genvar g;
    generate
        for (g = 0; g < 2; g = g + 1) begin : g_p
            assign p_x_flat[10*g +: 10] = px[g];
            assign p_y_flat[10*g +: 10] = py[g];
            assign p_alive_flat[g]      = palive[g] && (g == 0 || two_p);
            assign p_hp_flat[3*g +: 3]  = php[g];
            assign p_sh_flat[3*g +: 3]  = psh[g];
            assign p_en_flat[8*g +: 8]  = pen[g];
            assign p_dir_flat[4*g +: 4] = pdir[g];
            assign p_left_flat[g]       = pleft[g];
            assign p_move_flat[g]       = pmove[g];
            assign p_blink_flat[g]      = (pinv[g] != 0) && frame_cnt[2];
            assign p_wpn_flat[3*g +: 3] = pslot[g] ? pw1[g] : pw0[g];
            assign p_wlv_flat[2*g +: 2] = pslot[g] ? pl1[g] : pl0[g];
            assign p_wpn2_flat[3*g +: 3]= pslot[g] ? pw0[g] : pw1[g];
            assign p_muz_flat[g]        = (pmuz[g] != 0);
            assign p_form_flat[3*g +: 3]= pform[g];
            assign p_tr_flat[g]         = (ptr[g] != 0);
            assign p_down_flat[g]       = two_p && !palive[g] && state == ST_PLAY;
            assign p_rev_flat[7*g +: 7] = prev[g];
        end
        for (g = 0; g < NE; g = g + 1) begin : g_e
            assign e_x_flat[10*g +: 10] = ex[g];
            assign e_y_flat[10*g +: 10] = ey[g];
            assign e_alive_flat[g]      = ealive[g];
            assign e_type_flat[4*g +: 4]= etype[g];
            // 7-segment shows 3 / 2 / 1 as its cooldown runs out; transistor ON / OFF
            assign e_aux_flat[2*g +: 2] = (etype[g] == 4'd7)  ? ((ecd[g] >= 7'd60) ? 2'd0 : (ecd[g] >= 7'd30) ? 2'd1 : 2'd2) :
                                          (etype[g] == 4'd11) ? {1'b0, frame_cnt[7] ^ (g % 2 == 1)} : 2'd0;
            assign e_flash_flat[g]      = (eflash[g] != 0);
            assign e_summon_flat[g]     = (espawn[g] != 0);
            assign e_left_flat[g]       = eleft[g];
        end
        for (g = 0; g < NB; g = g + 1) begin : g_b
            assign b_x_flat[10*g +: 10] = bxq[g][11:2];
            assign b_y_flat[10*g +: 10] = byq[g][11:2];
            assign b_alive_flat[g]      = balv[g];
            assign b_kind_flat[3*g +: 3]= bkind[g];
        end
        for (g = 0; g < NK; g = g + 1) begin : g_k
            assign k_x_flat[10*g +: 10] = kxq[g][11:2];
            assign k_y_flat[10*g +: 10] = kyq[g][11:2];
            assign k_alive_flat[g]      = kalv[g];
            assign k_big_flat[g]        = kbig[g];
            assign k_pz_flat[3*g +: 3]  = kpz[g];
        end
        for (g = 0; g < NF; g = g + 1) begin : g_f
            assign f_x_flat[10*g +: 10] = fx[g];
            assign f_y_flat[10*g +: 10] = fy[g];
            assign f_alive_flat[g]      = falv[g];
            assign f_kind_flat[2*g +: 2]= fkind[g];
            assign f_life_flat[5*g +: 5]= flife[g];
            assign f_col_flat[4*g +: 4] = fcol[g];
        end
        for (g = 0; g < NI; g = g + 1) begin : g_i
            assign i_x_flat[10*g +: 10] = ix[g];
            assign i_y_flat[10*g +: 10] = iy[g];
            assign i_alive_flat[g]      = ialv[g];
            assign i_type_flat[3*g +: 3]= itype[g];
            assign i_data_flat[5*g +: 5]= idata[g];
        end
    endgenerate
    assign boss_x = bx_b, boss_y = by_b, boss_alive = balive, boss_hp = bhp, boss_maxhp = bmax;
    assign boss_kind = boss_k;
    assign gw_on = (gw_t != 0), gw_x = gw_xr, gw_y = gw_yr;
    genvar gq;
    generate for (gq = 0; gq < 4; gq = gq + 1) begin : g_gc
        assign gc_on[gq]   = (gc_t[gq] != 0);
        assign gc_soon[gq] = (gc_t[gq] != 0) && (gc_t[gq] < 6'd14);
        assign gc_x_flat[10*gq +: 10] = gc_xr[gq];
        assign gc_y_flat[10*gq +: 10] = gc_yr[gq];
    end endgenerate
    assign boss_flash = (bflash != 0);
endmodule
