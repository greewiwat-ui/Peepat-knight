// game_core: all game state and rules of Silicon Knight.
//
// Timing idea: the renderer reads the game state while the screen is drawn,
// and the game core only changes the state during vertical blanking.
// On every frame_tick (start of vblank, 60 Hz) a small sequencer walks
// through every object one at a time, a few clock cycles each:
//
//   PH_SPAWN  -> place new enemies at random free tiles (only after a room change)
//   PH_PLAYER -> move player 0, 1 (X then Y, sliding on walls), dash, shoot
//   PH_PBUL   -> move the 16 player bullets, hit walls / enemies
//   PH_ENEMY  -> move the 8 enemies toward a player, touch damage, enemy shooting
//   PH_EBUL   -> move the 8 enemy bullets, hit walls / players
//   PH_ROOM   -> room cleared?  next room?  game over?
//
// The whole update takes well under 1,000 cycles; vblank is 36,000 cycles.
//
// Movement uses one shared "wall checker": the sequencer loads a candidate
// position into (cx, cy) and next cycle four room_map lookups tell whether any
// corner of the hitbox would be inside a wall or crate.
//
// Sizes: players and enemies are 32x32 px (16x16 sprites drawn at 2x) with a
// 24x24 hitbox; bullets are 8x8 px.
module game_core (
    input  wire        clk,
    input  wire        rst,
    input  wire        frame_tick,
    input  wire [5:0]  p1_cmd,        // {dash, fire, right, left, down, up}
    input  wire [5:0]  p2_cmd,
    input  wire        start_btn,
    input  wire        two_player_sw, // SW0, latched when a game starts
    input  wire        auto_aim,      // SW1
    input  wire        pause,         // SW15
    input  wire [15:0] rnd,

    // ---- state for the renderer / HUD ----
    output reg  [1:0]  state,         // 0 title, 1 play, 2 game over
    output reg         two_p,
    output reg  [2:0]  room_tpl,
    output reg         door_open,
    output reg         room_clear,
    output reg  [7:0]  banner,        // >0 : show "ROOM nn" banner
    output reg  [15:0] score,         // 4-digit BCD
    output reg  [15:0] hiscore,       // 4-digit BCD
    output reg  [15:0] room_bcd,      // 4-digit BCD
    output reg  [7:0]  frame_cnt,

    output wire [19:0] p_x_flat, p_y_flat,     // 2 x 10 bits
    output wire [1:0]  p_alive_flat,
    output wire [5:0]  p_hp_flat,              // 2 x 3 bits (0..6)
    output wire [1:0]  p_left_flat,            // facing left -> mirror sprite
    output wire [1:0]  p_blink_flat,           // invincible & hidden this frame

    output wire [79:0] e_x_flat, e_y_flat,     // 8 x 10 bits
    output wire [7:0]  e_alive_flat,
    output wire [15:0] e_type_flat,            // 8 x 2 bits
    output wire [7:0]  e_flash_flat,

    output wire [159:0] b_x_flat, b_y_flat,    // 16 x 10 bits (player bullets)
    output wire [15:0]  b_alive_flat,
    output wire [15:0]  b_own_flat,            // 0 = P1, 1 = P2

    output wire [79:0] k_x_flat, k_y_flat,     // 8 x 10 bits (enemy bullets)
    output wire [7:0]  k_alive_flat,

    // ---- one-cycle sound / effect events ----
    output reg         ev_start, ev_shoot, ev_hit, ev_kill,
    output reg         ev_hurt, ev_clear, ev_over
);
    localparam ST_TITLE = 2'd0, ST_PLAY = 2'd1, ST_OVER = 2'd2;
    localparam NE = 8, NB = 16, NK = 8;
    localparam MAX_HP = 3'd6;

    localparam PH_IDLE = 3'd0, PH_SPAWN = 3'd1, PH_PLAYER = 3'd2, PH_PBUL = 3'd3,
               PH_ENEMY = 3'd4, PH_EBUL = 3'd5, PH_ROOM = 3'd6;

    // =====================================================================
    // Game objects
    // =====================================================================
    // players
    reg [9:0] px [0:1];
    reg [9:0] py [0:1];
    reg [2:0] php [0:1];
    reg       palive [0:1];
    reg [2:0] pdir [0:1];    // facing, 0=R 1=UR 2=U 3=UL 4=L 5=DL 6=D 7=DR
    reg [5:0] pinv [0:1];    // invincibility frames after a hit
    reg [3:0] pfcd [0:1];    // fire cooldown
    reg [4:0] pdash [0:1];   // dash timer: >16 dashing, 1..16 cooldown
    // enemies
    reg [9:0] ex [0:NE-1];
    reg [9:0] ey [0:NE-1];
    reg [1:0] etype [0:NE-1]; // 0 slime (chaser), 1 eye (shooter), 2 brute (tank)
    reg [2:0] ehp [0:NE-1];
    reg       ealive [0:NE-1];
    reg [6:0] ecd [0:NE-1];   // shooting cooldown
    reg [2:0] eflash [0:NE-1];// flash white after being hit
    reg [7:0] edet [0:NE-1];  // detour frames left (enemy got stuck on a crate)
    reg [1:0] edir [0:NE-1];  // detour direction: 0 up, 1 down (around a wall in X),
                              //                   2 left, 3 right (around a wall in Y)
    reg [5:0] eblk [0:NE-1];  // frames in a row this enemy has been pushing into a wall
    reg       xblk;           // the X move of the current enemy was blocked
    reg       xmoved;         // the current enemy really moved in X
    // player bullets
    reg [9:0] bx [0:NB-1];
    reg [9:0] by [0:NB-1];
    reg [2:0] bdir [0:NB-1];
    reg       bown [0:NB-1];
    reg       balive [0:NB-1];
    // enemy bullets
    reg [9:0] kx [0:NK-1];
    reg [9:0] ky [0:NK-1];
    reg [2:0] kdir [0:NK-1];
    reg       kalive [0:NK-1];

    reg [7:0] room_bin;     // room number in binary (difficulty)
    reg [3:0] spawn_left;
    reg [7:0] spawn_tries;
    reg [3:0] spawn_wait;
    reg [5:0] pend;         // score points still to add (added one per clock)
    reg       start_prev;

    // sequencer
    reg [2:0] ph;
    reg [3:0] idx;
    reg [1:0] sub;
    reg signed [4:0] tvy;   // saved Y velocity between the X and Y move steps

    integer i, i1, i2, i3, i4;

    // =====================================================================
    // Helper functions
    // =====================================================================
    function [9:0] addv(input [9:0] a, input signed [4:0] v);
        addv = a + {{5{v[4]}}, v};
    endfunction

    function [10:0] absdiff(input [10:0] a, input [10:0] b);
        absdiff = (a > b) ? a - b : b - a;
    endfunction

    // 8-way velocity. fast = player bullet (6 straight / 4 diagonal),
    // slow = enemy bullet (3 / 2)
    function signed [4:0] vel_x(input [2:0] d, input fast);
        case (d)
            3'd0:       vel_x = fast ?  5'sd6 :  5'sd3;
            3'd1, 3'd7: vel_x = fast ?  5'sd4 :  5'sd2;
            3'd3, 3'd5: vel_x = fast ? -5'sd4 : -5'sd2;
            3'd4:       vel_x = fast ? -5'sd6 : -5'sd3;
            default:    vel_x = 5'sd0;
        endcase
    endfunction
    function signed [4:0] vel_y(input [2:0] d, input fast);
        case (d)
            3'd2:       vel_y = fast ? -5'sd6 : -5'sd3;
            3'd1, 3'd3: vel_y = fast ? -5'sd4 : -5'sd2;
            3'd5, 3'd7: vel_y = fast ?  5'sd4 :  5'sd2;
            3'd6:       vel_y = fast ?  5'sd6 :  5'sd3;
            default:    vel_y = 5'sd0;
        endcase
    endfunction

    // direction (one of 8) from a vector
    function [2:0] dir8(input signed [10:0] dx, input signed [10:0] dy);
        reg [10:0] ax, ay;
        begin
            ax = dx[10] ? -dx : dx;
            ay = dy[10] ? -dy : dy;
            if ({1'b0, ax} > {ay, 1'b0})      dir8 = dx[10] ? 3'd4 : 3'd0;   // mostly horizontal
            else if ({1'b0, ay} > {ax, 1'b0}) dir8 = dy[10] ? 3'd2 : 3'd6;   // mostly vertical
            else if (!dx[10])                 dir8 = dy[10] ? 3'd1 : 3'd7;   // diagonal right
            else                              dir8 = dy[10] ? 3'd3 : 3'd5;   // diagonal left
        end
    endfunction

    // facing direction from the pressed D-pad buttons {right,left,down,up}
    function [2:0] dir_from_input(input [3:0] in, input [2:0] old);
        if (in[3])      dir_from_input = in[0] ? 3'd1 : in[1] ? 3'd7 : 3'd0;
        else if (in[2]) dir_from_input = in[0] ? 3'd3 : in[1] ? 3'd5 : 3'd4;
        else if (in[0]) dir_from_input = 3'd2;
        else if (in[1]) dir_from_input = 3'd6;
        else            dir_from_input = old;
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

    // number of enemies in room n: 2 + n, at most 8
    function [3:0] wave_size(input [7:0] n);
        wave_size = (n >= 8'd6) ? 4'd8 : n[3:0] + 4'd2;
    endfunction

    // =====================================================================
    // Shared wall checker: 4 corners of the hitbox at (cx, cy)
    // =====================================================================
    reg  [9:0] cx, cy;
    reg        csmall;               // 1 = bullet (8x8), 0 = character (24x24 inside 32x32)
    wire [9:0] hx0 = cx + (csmall ? 10'd2 : 10'd4);
    wire [9:0] hx1 = cx + (csmall ? 10'd5 : 10'd27);
    wire [9:0] hy0 = cy + (csmall ? 10'd2 : 10'd4);
    wire [9:0] hy1 = cy + (csmall ? 10'd5 : 10'd27);
    wire s00, s01, s10, s11;
    room_map rm00 (.tpl(room_tpl), .door_open(door_open), .tx(hx0[9:4]), .ty(hy0[8:4]), .kind(), .solid(s00));
    room_map rm01 (.tpl(room_tpl), .door_open(door_open), .tx(hx1[9:4]), .ty(hy0[8:4]), .kind(), .solid(s01));
    room_map rm10 (.tpl(room_tpl), .door_open(door_open), .tx(hx0[9:4]), .ty(hy1[8:4]), .kind(), .solid(s10));
    room_map rm11 (.tpl(room_tpl), .door_open(door_open), .tx(hx1[9:4]), .ty(hy1[8:4]), .kind(), .solid(s11));
    // positions that wrapped below 0 or are beyond the screen are blocked too
    wire offscreen = (hx1 >= 10'd640) || (hy1 >= 10'd480);
    wire blocked   = s00 | s01 | s10 | s11 | offscreen;

    // =====================================================================
    // Combinational helpers for the object currently being processed
    // =====================================================================
    wire       cur_p   = idx[0];
    wire [5:0] cur_cmd = cur_p ? p2_cmd : p1_cmd;

    // nearest live enemy to the current player (for auto-aim)
    reg [10:0] best_d, d_tmp;
    reg [2:0]  best_e;
    reg        any_enemy;
    always @* begin
        best_d = 11'h7FF; best_e = 3'd0; any_enemy = 1'b0;
        for (i1 = 0; i1 < NE; i1 = i1 + 1) begin
            d_tmp = absdiff({1'b0, ex[i1]}, {1'b0, px[cur_p]}) + absdiff({1'b0, ey[i1]}, {1'b0, py[cur_p]});
            if (ealive[i1] && d_tmp < best_d) begin
                best_d = d_tmp; best_e = i1[2:0]; any_enemy = 1'b1;
            end
        end
    end
    wire [2:0] aim_dir = dir8($signed({1'b0, ex[best_e]}) - $signed({1'b0, px[cur_p]}),
                              $signed({1'b0, ey[best_e]}) - $signed({1'b0, py[cur_p]}));

    // can player p be hurt right now?
    wire hurtable0 = palive[0] && (pinv[0] == 0) && (pdash[0] <= 5'd16);
    wire hurtable1 = palive[1] && two_p && (pinv[1] == 0) && (pdash[1] <= 5'd16);

    // target player of the current enemy: odd enemies chase P2 when both are alive
    wire       tgt   = two_p && palive[1] && (!palive[0] || idx[0]);
    wire signed [10:0] tdx = $signed({1'b0, px[tgt]}) - $signed({1'b0, ex[idx[2:0]]});
    wire signed [10:0] tdy = $signed({1'b0, py[tgt]}) - $signed({1'b0, ey[idx[2:0]]});

    // free bullet slots (priority encoders)
    reg [3:0] free_b; reg has_free_b;
    reg [2:0] free_k; reg has_free_k;
    always @* begin
        free_b = 4'd0; has_free_b = 1'b0;
        for (i2 = NB - 1; i2 >= 0; i2 = i2 - 1)
            if (!balive[i2]) begin free_b = i2[3:0]; has_free_b = 1'b1; end
        free_k = 3'd0; has_free_k = 1'b0;
        for (i2 = NK - 1; i2 >= 0; i2 = i2 - 1)
            if (!kalive[i2]) begin free_k = i2[2:0]; has_free_k = 1'b1; end
    end

    // which enemy does an 8x8 bullet at (cx, cy) hit?
    reg [2:0] hit_e; reg hit_any;
    always @* begin
        hit_e = 3'd0; hit_any = 1'b0;
        for (i3 = NE - 1; i3 >= 0; i3 = i3 - 1)
            if (ealive[i3] &&
                absdiff({1'b0, cx} + 11'd4, {1'b0, ex[i3]} + 11'd16) < 11'd16 &&
                absdiff({1'b0, cy} + 11'd4, {1'b0, ey[i3]} + 11'd16) < 11'd16) begin
                hit_e = i3[2:0]; hit_any = 1'b1;
            end
    end

    // does the current enemy body touch a player?
    wire touch0 = hurtable0 &&
        absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[0]}) < 11'd22 &&
        absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[0]}) < 11'd22;
    wire touch1 = hurtable1 &&
        absdiff({1'b0, ex[idx[2:0]]}, {1'b0, px[1]}) < 11'd22 &&
        absdiff({1'b0, ey[idx[2:0]]}, {1'b0, py[1]}) < 11'd22;

    // does an enemy bullet at (cx, cy) hit a player?
    wire shot0 = hurtable0 &&
        absdiff({1'b0, cx} + 11'd4, {1'b0, px[0]} + 11'd16) < 11'd12 &&
        absdiff({1'b0, cy} + 11'd4, {1'b0, py[0]} + 11'd16) < 11'd12;
    wire shot1 = hurtable1 &&
        absdiff({1'b0, cx} + 11'd4, {1'b0, px[1]} + 11'd16) < 11'd12 &&
        absdiff({1'b0, cy} + 11'd4, {1'b0, py[1]} + 11'd16) < 11'd12;

    reg any_enemy_alive;
    always @* begin
        any_enemy_alive = 1'b0;
        for (i4 = 0; i4 < NE; i4 = i4 + 1) any_enemy_alive = any_enemy_alive | ealive[i4];
    end

    wire start_edge = start_btn & ~start_prev;

    // =====================================================================
    // Main sequential logic
    // =====================================================================
    reg  [5:0] add_pts;            // points earned in this clock (blocking temp)
    reg  [1:0] hurt;               // players hurt in this clock (blocking temp)
    reg        last;               // last object of the phase (blocking temp)
    reg  signed [4:0] vx, vy;      // blocking temps
    reg  [2:0] sp;
    reg  [5:0] sx, sy;             // spawn tile candidates
    reg  [1:0] new_type;

    // move on to the next object, or the next phase after the last one
    task next_obj(input [3:0] last_idx, input [2:0] next_ph);
        begin
            sub <= 2'd0;
            if (idx == last_idx) begin idx <= 4'd0; ph <= next_ph; end
            else idx <= idx + 1'b1;
        end
    endtask

    // put players at the room entrance, clear bullets, prepare a new wave
    task enter_room(input [7:0] n);
        begin
            px[0] <= 10'd32; py[0] <= 10'd240;     // lined up with the doors
            px[1] <= 10'd32; py[1] <= 10'd288;
            pdir[0] <= 3'd0; pdir[1] <= 3'd0;
            for (i = 0; i < NB; i = i + 1) balive[i] <= 1'b0;
            for (i = 0; i < NK; i = i + 1) kalive[i] <= 1'b0;
            for (i = 0; i < NE; i = i + 1) ealive[i] <= 1'b0;
            door_open   <= 1'b0;
            room_clear  <= 1'b0;
            spawn_left  <= wave_size(n);
            spawn_tries <= 8'd0;
            spawn_wait  <= 4'd0;
            banner      <= 8'd120;
        end
    endtask

    always @(posedge clk) begin
        // default: events are single-cycle pulses
        ev_start <= 1'b0; ev_shoot <= 1'b0; ev_hit <= 1'b0; ev_kill <= 1'b0;
        ev_hurt  <= 1'b0; ev_clear <= 1'b0; ev_over <= 1'b0;
        add_pts = 6'd0;
        hurt    = 2'b00;

        if (rst) begin
            state <= ST_TITLE; ph <= PH_IDLE; idx <= 0; sub <= 0;
            two_p <= 1'b0; room_tpl <= 3'd0; door_open <= 1'b0; room_clear <= 1'b0;
            banner <= 0; score <= 0; hiscore <= 0; room_bcd <= 16'h0001; room_bin <= 8'd1;
            frame_cnt <= 0; pend <= 0; start_prev <= 1'b1;
            spawn_left <= 0; spawn_tries <= 0; spawn_wait <= 0;
            cx <= 0; cy <= 0; csmall <= 0; tvy <= 0;
            for (i = 0; i < 2; i = i + 1) begin
                px[i] <= 10'd32; py[i] <= 10'd232; php[i] <= MAX_HP; palive[i] <= 1'b0;
                pdir[i] <= 0; pinv[i] <= 0; pfcd[i] <= 0; pdash[i] <= 0;
            end
            for (i = 0; i < NE; i = i + 1) begin
                ex[i] <= 0; ey[i] <= 0; etype[i] <= 0; ehp[i] <= 0;
                ealive[i] <= 1'b0; ecd[i] <= 0; eflash[i] <= 0; edet[i] <= 0; edir[i] <= 0; eblk[i] <= 0;
            end
            for (i = 0; i < NB; i = i + 1) begin
                bx[i] <= 0; by[i] <= 0; bdir[i] <= 0; bown[i] <= 0; balive[i] <= 1'b0;
            end
            for (i = 0; i < NK; i = i + 1) begin
                kx[i] <= 0; ky[i] <= 0; kdir[i] <= 0; kalive[i] <= 1'b0;
            end
        end else begin
            // ------------------------------------------------------------
            // once per frame: menus and starting the update sequence
            // ------------------------------------------------------------
            if (frame_tick) begin
                start_prev <= start_btn;
                frame_cnt  <= frame_cnt + 1'b1;
                case (state)
                ST_TITLE: if (start_edge) begin
                    // ---- new game ----
                    state    <= ST_PLAY;
                    two_p    <= two_player_sw;
                    score    <= 16'h0000;
                    pend     <= 6'd0;
                    room_bin <= 8'd1;
                    room_bcd <= 16'h0001;
                    room_tpl <= 3'd0;
                    palive[0] <= 1'b1;          php[0] <= MAX_HP;
                    palive[1] <= two_player_sw; php[1] <= MAX_HP;
                    for (i = 0; i < 2; i = i + 1) begin
                        pinv[i] <= 6'd0; pfcd[i] <= 4'd8; pdash[i] <= 5'd0;
                    end
                    enter_room(8'd1);
                    ev_start <= 1'b1;
                end
                ST_PLAY: if (!pause) begin
                    ph  <= (spawn_left != 0) ? PH_SPAWN : PH_PLAYER;
                    idx <= 4'd0; sub <= 2'd0;
                    if (banner != 0) banner <= banner - 1'b1;
                end
                ST_OVER: begin
                    if (score > hiscore) hiscore <= score;   // BCD keeps numeric order
                    if (start_edge) state <= ST_TITLE;
                end
                default: state <= ST_TITLE;
                endcase
            end

            // ------------------------------------------------------------
            // the update sequencer (runs during vblank)
            // ------------------------------------------------------------
            else if (state == ST_PLAY) begin
                case (ph)
                // ---------------- spawn enemies ----------------
                PH_SPAWN: begin
                    if (spawn_left == 0 || idx == NE || spawn_tries == 8'hFF) begin
                        spawn_left <= 4'd0;
                        ph <= PH_PLAYER; idx <= 4'd0; sub <= 2'd0;
                    end else if (sub == 2'd0) begin
                        // wait 16 clocks so the LFSR gives a fresh number
                        spawn_wait <= spawn_wait + 1'b1;
                        if (spawn_wait == 4'hF) begin
                            spawn_tries <= spawn_tries + 1'b1;
                            sx = {1'b0, rnd[4:0]} + 6'd14;     // tile 14..45
                            sy = {1'b0, rnd[9:5]} + 6'd4;      // tile 4..35
                            if (sx <= 6'd36 && sy <= 6'd26) begin
                                cx <= {sx, 4'b0}; cy <= {sy[4:0], 4'b0}; csmall <= 1'b0;
                                sub <= 2'd1;
                            end
                        end
                    end else begin
                        if (!blocked) begin
                            // choose the enemy type: harder types appear in later rooms
                            if (room_bin < 8'd2)      new_type = 2'd0;
                            else if (room_bin < 8'd4) new_type = (rnd[12:11] == 2'd0) ? 2'd1 : 2'd0;
                            else                      new_type = (rnd[12:11] == 2'd0) ? 2'd1 :
                                                                 (rnd[12:11] == 2'd1) ? 2'd2 : 2'd0;
                            ex[idx[2:0]]     <= cx;
                            ey[idx[2:0]]     <= cy;
                            etype[idx[2:0]]  <= new_type;
                            ehp[idx[2:0]]    <= (new_type == 2'd0) ? 3'd1 : (new_type == 2'd1) ? 3'd2 : 3'd4;
                            ecd[idx[2:0]]    <= 7'd60 + {2'b0, rnd[4:0]};
                            eflash[idx[2:0]] <= 3'd0;
                            edet[idx[2:0]]   <= 8'd0;
                            eblk[idx[2:0]]   <= 6'd0;
                            ealive[idx[2:0]] <= 1'b1;
                            idx        <= idx + 1'b1;
                            spawn_left <= spawn_left - 1'b1;
                        end
                        sub <= 2'd0;
                    end
                end

                // ---------------- players ----------------
                PH_PLAYER: begin
                    if (!palive[cur_p] || (cur_p && !two_p)) begin
                        next_obj(4'd1, PH_PBUL);
                    end else case (sub)
                    2'd0: begin
                        // timers
                        if (pinv[cur_p] != 0) pinv[cur_p] <= pinv[cur_p] - 1'b1;
                        if (pfcd[cur_p] != 0) pfcd[cur_p] <= pfcd[cur_p] - 1'b1;
                        if (cur_cmd[5] && pdash[cur_p] == 0) pdash[cur_p] <= 5'd24;  // start a dash
                        else if (pdash[cur_p] != 0)          pdash[cur_p] <= pdash[cur_p] - 1'b1;
                        sp = (pdash[cur_p] > 5'd16) ? 3'd6 : 3'd3;                   // dash = double speed
                        vx = cur_cmd[3] ? $signed({2'b0, sp}) : cur_cmd[2] ? -$signed({2'b0, sp}) : 5'sd0;
                        vy = cur_cmd[1] ? $signed({2'b0, sp}) : cur_cmd[0] ? -$signed({2'b0, sp}) : 5'sd0;
                        pdir[cur_p] <= dir_from_input(cur_cmd[3:0], pdir[cur_p]);
                        cx <= addv(px[cur_p], vx); cy <= py[cur_p]; csmall <= 1'b0;
                        tvy <= vy;
                        sub <= 2'd1;
                    end
                    2'd1: begin                                // X move result, try Y
                        if (!blocked) px[cur_p] <= cx;
                        else          cx <= px[cur_p];
                        cy  <= addv(py[cur_p], tvy);
                        sub <= 2'd2;
                    end
                    default: begin                             // Y move result, shoot
                        if (!blocked) py[cur_p] <= cy;
                        if (cur_cmd[4] && pfcd[cur_p] == 0 && has_free_b) begin
                            bx[free_b]     <= cx + 10'd12;
                            by[free_b]     <= (blocked ? py[cur_p] : cy) + 10'd12;
                            bdir[free_b]   <= (auto_aim && any_enemy) ? aim_dir : pdir[cur_p];
                            bown[free_b]   <= cur_p;
                            balive[free_b] <= 1'b1;
                            pfcd[cur_p]    <= 4'd9;               // ~6 shots per second
                            ev_shoot       <= 1'b1;
                        end
                        next_obj(4'd1, PH_PBUL);
                    end
                    endcase
                end

                // ---------------- player bullets ----------------
                PH_PBUL: begin
                    if (!balive[idx]) begin
                        next_obj(NB - 1, PH_ENEMY);
                    end else if (sub == 2'd0) begin
                        cx <= addv(bx[idx], vel_x(bdir[idx], 1'b1));
                        cy <= addv(by[idx], vel_y(bdir[idx], 1'b1));
                        csmall <= 1'b1;
                        sub <= 2'd1;
                    end else begin
                        if (blocked) begin
                            balive[idx] <= 1'b0;
                        end else if (hit_any) begin
                            balive[idx]    <= 1'b0;
                            eflash[hit_e]  <= 3'd4;
                            if (ehp[hit_e] <= 3'd1) begin
                                ealive[hit_e] <= 1'b0;
                                add_pts = add_pts + 6'd1;
                                ev_kill <= 1'b1;
                            end else begin
                                ehp[hit_e] <= ehp[hit_e] - 1'b1;
                                ev_hit <= 1'b1;
                            end
                        end else begin
                            bx[idx] <= cx; by[idx] <= cy;
                        end
                        next_obj(NB - 1, PH_ENEMY);
                    end
                end

                // ---------------- enemies ----------------
                PH_ENEMY: begin
                    if (!ealive[idx[2:0]]) begin
                        next_obj(NE - 1, PH_EBUL);
                    end else case (sub)
                    2'd0: begin
                        if (eflash[idx[2:0]] != 0) eflash[idx[2:0]] <= eflash[idx[2:0]] - 1'b1;
                        // speed per type: slime fast, brute slow, eye very slow
                        case (etype[idx[2:0]])
                            2'd0:    sp = (room_bin >= 8'd5 && frame_cnt[0]) ? 3'd2 : 3'd1;
                            2'd1:    sp = (frame_cnt[1:0] == 2'd0) ? 3'd1 : 3'd0;
                            default: sp = frame_cnt[0] ? 3'd1 : 3'd0;
                        endcase
                        // chase: step toward the target player
                        vx = (tdx >  11'sd1) ?  $signed({2'b0, sp}) :
                             (tdx < -11'sd1) ? -$signed({2'b0, sp}) : 5'sd0;
                        vy = (tdy >  11'sd1) ?  $signed({2'b0, sp}) :
                             (tdy < -11'sd1) ? -$signed({2'b0, sp}) : 5'sd0;
                        if (edet[idx[2:0]] != 0) begin
                            // detour (wall following): keep pushing toward the player on
                            // the blocked axis and slide along the wall on the other axis
                            if (sp == 3'd0) sp = 3'd1;
                            case (edir[idx[2:0]])
                                2'd0:    vy = -$signed({2'b0, sp});
                                2'd1:    vy =  $signed({2'b0, sp});
                                2'd2:    vx = -$signed({2'b0, sp});
                                default: vx =  $signed({2'b0, sp});
                            endcase
                            edet[idx[2:0]] <= edet[idx[2:0]] - 1'b1;
                        end
                        cx <= addv(ex[idx[2:0]], vx); cy <= ey[idx[2:0]]; csmall <= 1'b0;
                        tvy <= vy;
                        sub <= 2'd1;
                    end
                    2'd1: begin
                        xblk   <= blocked && (cx != ex[idx[2:0]]);
                        xmoved <= !blocked && (cx != ex[idx[2:0]]);
                        if (!blocked) ex[idx[2:0]] <= cx;
                        else          cx <= ex[idx[2:0]];
                        cy  <= addv(ey[idx[2:0]], tvy);
                        sub <= 2'd2;
                    end
                    default: begin
                        if (!blocked) ey[idx[2:0]] <= cy;
                        // count how long this enemy keeps pushing into a wall
                        if (xblk || (blocked && cy != ey[idx[2:0]]))
                            eblk[idx[2:0]] <= (eblk[idx[2:0]] == 6'd63) ? 6'd63 : eblk[idx[2:0]] + 1'b1;
                        else
                            eblk[idx[2:0]] <= 6'd0;
                        if (edet[idx[2:0]] == 0) begin
                            // stuck: no movement at all although a move was blocked, or
                            // pushing into a wall for 40 frames (sliding up and down behind it)
                            // -> start a detour along the wall
                            if ((!xmoved && (blocked || cy == ey[idx[2:0]]) &&
                                 (xblk || (blocked && cy != ey[idx[2:0]]))) ||
                                eblk[idx[2:0]] >= 6'd40) begin
                                eblk[idx[2:0]] <= 6'd0;
                                // follow the wall until past it (at most ~3.5 s)
                                edet[idx[2:0]] <= 8'd160 + {2'b0, rnd[5:0]};
                                // go around on the player's side first (random if lined up)
                                if (xblk) edir[idx[2:0]] <= {1'b0, (tdy == 0) ? rnd[5] : !tdy[10]};
                                else      edir[idx[2:0]] <= {1'b1, (tdx == 0) ? rnd[5] : !tdx[10]};
                            end
                        end else if (!edir[idx[2:0]][1] && xmoved) begin
                            edet[idx[2:0]] <= 8'd0;                    // got past the wall in X
                        end else if (edir[idx[2:0]][1] && !blocked && cy != ey[idx[2:0]]) begin
                            edet[idx[2:0]] <= 8'd0;                    // got past the wall in Y
                        end else if (!edir[idx[2:0]][1] ? (blocked && cy != ey[idx[2:0]]) : xblk) begin
                            edir[idx[2:0]] <= edir[idx[2:0]] ^ 2'b01;  // slide blocked too: turn around
                        end
                        // touching a player hurts them
                        hurt = {touch1, touch0};
                        // the eye shoots at its target
                        if (etype[idx[2:0]] == 2'd1) begin
                            if (ecd[idx[2:0]] == 0) begin
                                if (has_free_k) begin
                                    kx[free_k]     <= ex[idx[2:0]] + 10'd12;
                                    ky[free_k]     <= ey[idx[2:0]] + 10'd12;
                                    kdir[free_k]   <= dir8(tdx, tdy);
                                    kalive[free_k] <= 1'b1;
                                end
                                // faster shooting in later rooms
                                // reload = 90 - 6*room (40 from room 8 on) + random 0..31, max 121
                                ecd[idx[2:0]] <= ((room_bin >= 8'd8) ? 7'd40
                                                  : 7'd90 - {2'b0, room_bin[2:0], 2'b0} - {3'b0, room_bin[2:0], 1'b0})
                                                 + {2'b0, rnd[4:0]};
                            end else ecd[idx[2:0]] <= ecd[idx[2:0]] - 1'b1;
                        end
                        next_obj(NE - 1, PH_EBUL);
                    end
                    endcase
                end

                // ---------------- enemy bullets ----------------
                PH_EBUL: begin
                    if (!kalive[idx[2:0]]) begin
                        next_obj(NK - 1, PH_ROOM);
                    end else if (sub == 2'd0) begin
                        cx <= addv(kx[idx[2:0]], vel_x(kdir[idx[2:0]], 1'b0));
                        cy <= addv(ky[idx[2:0]], vel_y(kdir[idx[2:0]], 1'b0));
                        csmall <= 1'b1;
                        sub <= 2'd1;
                    end else begin
                        if (blocked) kalive[idx[2:0]] <= 1'b0;
                        else if (shot0 || shot1) begin
                            kalive[idx[2:0]] <= 1'b0;
                            hurt = {shot1, shot0};
                        end else begin
                            kx[idx[2:0]] <= cx; ky[idx[2:0]] <= cy;
                        end
                        next_obj(NK - 1, PH_ROOM);
                    end
                end

                // ---------------- room logic ----------------
                PH_ROOM: begin
                    ph <= PH_IDLE;
                    if (!palive[0] && (!two_p || !palive[1])) begin
                        state   <= ST_OVER;                       // everybody is down
                        ev_over <= 1'b1;
                    end else if (!room_clear && !any_enemy_alive && spawn_left == 0) begin
                        room_clear <= 1'b1;                       // open the exit door
                        door_open  <= 1'b1;
                        add_pts    = add_pts + 6'd5;
                        ev_clear   <= 1'b1;
                    end else if (room_clear &&
                                 ((palive[0] && px[0] >= 10'd600) ||
                                  (two_p && palive[1] && px[1] >= 10'd600))) begin
                        // walked through the door: next room
                        room_bin <= (room_bin == 8'hFF) ? room_bin : room_bin + 1'b1;
                        room_bcd <= bcd_inc(room_bcd);
                        room_tpl <= (rnd[2:0] == 3'd0) ? 3'd1 : rnd[2:0];
                        // a fallen partner comes back with 2 HP
                        if (two_p && !palive[0]) begin palive[0] <= 1'b1; php[0] <= 3'd2; end
                        if (two_p && !palive[1]) begin palive[1] <= 1'b1; php[1] <= 3'd2; end
                        enter_room(room_bin + 1'b1);
                    end
                end

                default: ;   // PH_IDLE
                endcase
            end

            // ------------------------------------------------------------
            // apply damage (from enemy bodies or enemy bullets)
            // ------------------------------------------------------------
            for (i = 0; i < 2; i = i + 1)
                if (hurt[i]) begin
                    pinv[i] <= 6'd60;                 // 1 s of invincibility
                    if (php[i] <= 3'd1) begin php[i] <= 3'd0; palive[i] <= 1'b0; end
                    else php[i] <= php[i] - 1'b1;
                end
            if (hurt != 2'b00) ev_hurt <= 1'b1;

            // ------------------------------------------------------------
            // score: add the pending points one per clock (BCD)
            // ------------------------------------------------------------
            if (pend != 0) begin
                score <= bcd_inc(score);
                pend  <= pend - 1'b1 + add_pts;
            end else begin
                pend  <= add_pts;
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
            assign p_left_flat[g]       = (pdir[g] >= 3'd3) && (pdir[g] <= 3'd5);
            assign p_blink_flat[g]      = (pinv[g] != 0) && frame_cnt[2];
        end
        for (g = 0; g < NE; g = g + 1) begin : g_e
            assign e_x_flat[10*g +: 10] = ex[g];
            assign e_y_flat[10*g +: 10] = ey[g];
            assign e_alive_flat[g]      = ealive[g];
            assign e_type_flat[2*g +: 2]= etype[g];
            assign e_flash_flat[g]      = (eflash[g] != 0);
        end
        for (g = 0; g < NB; g = g + 1) begin : g_b
            assign b_x_flat[10*g +: 10] = bx[g];
            assign b_y_flat[10*g +: 10] = by[g];
            assign b_alive_flat[g]      = balive[g];
            assign b_own_flat[g]        = bown[g];
        end
        for (g = 0; g < NK; g = g + 1) begin : g_k
            assign k_x_flat[10*g +: 10] = kx[g];
            assign k_y_flat[10*g +: 10] = ky[g];
            assign k_alive_flat[g]      = kalive[g];
        end
    endgenerate
endmodule
