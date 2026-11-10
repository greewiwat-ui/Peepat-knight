// room_map: what is at tile (tx, ty) in the current room.
// The screen is 40 x 30 tiles of 16 x 16 px. Rows 0-1 are the HUD,
// rows 2-29 are the room. The outer ring is wall; the exit door is on the
// right wall (tiles (39,15) and (39,16)) and opens when the room is cleared.
//
// Eight room templates add crates inside the room. Template 0 is the empty
// starting room; templates 1-7 are picked at random by the LFSR.
// All templates keep the player spawn area (left side) and the path to the
// exit door clear.
//
// kind: 0 floor, 1 wall, 2 crate, 3 door (closed), 4 door (open)
module room_map (
    input  wire [2:0] tpl,
    input  wire       door_open,
    input  wire [5:0] tx,        // 0..39
    input  wire [4:0] ty,        // 0..29
    output reg  [2:0] kind,
    output wire       solid
);
    reg crate;

    always @* begin
        // ---------------- crates for each template ----------------
        case (tpl)
            3'd1: crate = // four pillars + centre block
                  ((tx >= 10 && tx <= 11) && (ty >= 7  && ty <= 8 )) ||
                  ((tx >= 27 && tx <= 28) && (ty >= 7  && ty <= 8 )) ||
                  ((tx >= 10 && tx <= 11) && (ty >= 23 && ty <= 24)) ||
                  ((tx >= 27 && tx <= 28) && (ty >= 23 && ty <= 24)) ||
                  ((tx >= 18 && tx <= 20) && (ty >= 15 && ty <= 16));
            3'd2: crate = // two long bars
                  ((tx >= 12 && tx <= 27) && (ty == 9 || ty == 22));
            3'd3: crate = // three vertical walls
                  (tx == 13 && ((ty >= 4 && ty <= 12) || (ty >= 19 && ty <= 27))) ||
                  (tx == 26 && (ty >= 9 && ty <= 20));
            3'd4: crate = // cross
                  ((tx >= 19 && tx <= 20) && (ty >= 9  && ty <= 22)) ||
                  ((tx >= 13 && tx <= 26) && (ty >= 15 && ty <= 16));
            3'd5: crate = // four L-shaped corners
                  ((ty == 6  && tx >= 8  && tx <= 12) || (tx == 8  && ty >= 6  && ty <= 10)) ||
                  ((ty == 6  && tx >= 27 && tx <= 31) || (tx == 31 && ty >= 6  && ty <= 10)) ||
                  ((ty == 25 && tx >= 8  && tx <= 12) || (tx == 8  && ty >= 21 && ty <= 25)) ||
                  ((ty == 25 && tx >= 27 && tx <= 31) || (tx == 31 && ty >= 21 && ty <= 25));
            3'd6: crate = // grid of single crates
                  (tx == 10 || tx == 16 || tx == 22 || tx == 28) &&
                  (ty == 7  || ty == 13 || ty == 19 || ty == 25);
            3'd7: crate = // two diagonal lines of crates, wide gaps between them
                  (tx[1:0] == 2'd2) && (
                    ((tx >= 10 && tx <= 26) && ({1'b0, ty} == tx - 6'd4)) ||
                    ((tx >= 14 && tx <= 30) && ({1'b0, ty} == 6'd40 - tx)));
            default: crate = 1'b0;
        endcase

        // ---------------- layout priority ----------------
        if (tx >= 40 || ty >= 30 || ty < 2)
            kind = 3'd1;                                   // HUD / off-screen counts as wall
        else if (tx == 39 && (ty == 15 || ty == 16))
            kind = door_open ? 3'd4 : 3'd3;                // exit door
        else if (tx == 0 || tx == 39 || ty == 2 || ty == 29)
            kind = 3'd1;                                   // outer wall
        else if (crate)
            kind = 3'd2;
        else
            kind = 3'd0;
    end

    assign solid = (kind == 3'd1) || (kind == 3'd2) || (kind == 3'd3);
endmodule
