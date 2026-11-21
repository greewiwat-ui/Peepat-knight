// room_map: what is at tile (tx, ty) in the current room.
// The screen is 40 x 30 tiles of 16 x 16 px. Rows 0-1 are the HUD,
// rows 2-29 are the room, surrounded by a ring of wall.
//
// There is a 2-tile doorway in the middle of each wall:
//   N (side 0): tiles (19,2),(20,2)     E (side 1): tiles (39,15),(39,16)
//   S (side 2): tiles (19,29),(20,29)   W (side 3): tiles (0,15),(0,16)
// door_state holds 2 bits per side: 0 sealed (plain wall), 1 locked (red bars),
// 2 open (walkable).
//
// Eight crate layouts (templates). Template 0 is empty. Crates are never placed
// in the centre of the room (chest / shrine / portal / boss spot) or in front
// of a doorway, so every layout can always be crossed.
//
// Picture rooms (pic = 1 classroom, 2 lecture hall, 3 meeting room, 4 club room): the room is a drawn picture
// (see bg_rom.v). Solid areas come from rooms_layout, in 8 x 8 px cells, so the
// two sub-tile bits sx, sy (bit 3 of the pixel position) are needed too.
// A picture room has one doorway, S, at tiles (19,29),(20,29).
//
// kind: 0 floor, 1 wall, 2 crate, 3 door locked, 4 door open
module room_map (
    input  wire [2:0] pic,       // 0 = tile room (unused now), 1-4 = picture room
    input  wire [2:0] tpl,
    input  wire [7:0] door_state,
    input  wire [5:0] tx,        // 0..39
    input  wire [4:0] ty,        // 0..29
    input  wire       sx, sy,    // which half of the tile (picture rooms only)
    output reg  [2:0] kind,
    output wire       solid
);
    wire pic_solid;
    rooms_layout u_lay (.pic(pic), .cx({tx, sx}), .cy({ty, sy}), .solid(pic_solid));

    reg crate, keep_clear;
    reg [1:0] ds;
    reg       is_door;

    always @* begin
        // ---------------- crates for each template ----------------
        case (tpl)
            3'd1: crate = // eight pillars
                  (((tx >= 9 && tx <= 10) || (tx >= 29 && tx <= 30)) && ((ty >= 7 && ty <= 8) || (ty >= 23 && ty <= 24))) ||
                  (((tx >= 14 && tx <= 15) || (tx >= 24 && tx <= 25)) && ((ty >= 10 && ty <= 11) || (ty >= 20 && ty <= 21)));
            3'd2: crate = // four bars with a gap in the middle
                  ((ty == 9 || ty == 22) && ((tx >= 6 && tx <= 14) || (tx >= 25 && tx <= 33)));
            3'd3: crate = // four walls
                  ((tx == 11 || tx == 28) && ((ty >= 4 && ty <= 10) || (ty >= 21 && ty <= 27)));
            3'd4: crate = // square arena around the centre
                  (((tx == 12 || tx == 27) && ty >= 8 && ty <= 23) ||
                   ((ty == 8 || ty == 23) && tx >= 12 && tx <= 27)) &&
                  !(tx >= 17 && tx <= 22) && !(ty >= 13 && ty <= 18);
            3'd5: crate = // four L-shaped corners
                  ((ty == 6  && tx >= 7  && tx <= 12) || (tx == 7  && ty >= 6  && ty <= 11)) ||
                  ((ty == 6  && tx >= 27 && tx <= 32) || (tx == 32 && ty >= 6  && ty <= 11)) ||
                  ((ty == 25 && tx >= 7  && tx <= 12) || (tx == 7  && ty >= 20 && ty <= 25)) ||
                  ((ty == 25 && tx >= 27 && tx <= 32) || (tx == 32 && ty >= 20 && ty <= 25));
            3'd6: crate = // grid of single crates
                  (tx == 7 || tx == 13 || tx == 26 || tx == 32) &&
                  (ty == 6 || ty == 11 || ty == 20 || ty == 25);
            3'd7: crate = // two diagonal lines of crates
                  (tx[1:0] == 2'd2) && (
                    ((tx >= 6 && tx <= 34) && ({1'b0, ty} == tx - 6'd4)) ||
                    ((tx >= 6 && tx <= 34) && ({1'b0, ty} == 6'd40 - tx)));
            default: crate = 1'b0;
        endcase
        // centre and the area in front of every doorway stay free
        keep_clear = (tx >= 16 && tx <= 23 && ty >= 12 && ty <= 19) ||   // centre
                     (tx >= 16 && tx <= 23 && ty <= 6)  ||                // N doorway
                     (tx >= 16 && tx <= 23 && ty >= 25) ||                // S doorway
                     (ty >= 12 && ty <= 19 && tx <= 4)  ||                // W doorway
                     (ty >= 12 && ty <= 19 && tx >= 35);                  // E doorway

        // ---------------- doorways ----------------
        is_door = 1'b1;
        if      (ty == 2  && (tx == 19 || tx == 20)) ds = door_state[1:0];
        else if (tx == 39 && (ty == 15 || ty == 16)) ds = door_state[3:2];
        else if (ty == 29 && (tx == 19 || tx == 20)) ds = door_state[5:4];
        else if (tx == 0  && (ty == 15 || ty == 16)) ds = door_state[7:6];
        else begin is_door = 1'b0; ds = 2'd0; end

        // ---------------- layout priority ----------------
        if (pic != 3'd0) begin
            if (ty == 29 && (tx == 19 || tx == 20) && door_state[5:4] != 2'd0)
                kind = (door_state[5:4] == 2'd2) ? 3'd4 : 3'd3;
            else
                kind = pic_solid ? 3'd1 : 3'd0;
        end else if (tx >= 40 || ty >= 30 || ty < 2)
            kind = 3'd1;                                    // HUD / off-screen counts as wall
        else if (is_door && ds != 2'd0)
            kind = (ds == 2'd2) ? 3'd4 : 3'd3;
        else if (tx == 0 || tx == 39 || ty == 2 || ty == 29)
            kind = 3'd1;                                    // outer wall
        else if (crate && !keep_clear)
            kind = 3'd2;
        else
            kind = 3'd0;
    end

    assign solid = (kind == 3'd1) || (kind == 3'd2) || (kind == 3'd3);
endmodule
