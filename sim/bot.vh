// bot.vh: a simple automatic player for the testbenches (Player 1, board buttons).
// Included inside a testbench module that has: reg btnu, btnd, btnl, btnr, btnc;
// and a `top` instance called dut. Call bot_step once per frame.
//
//  - enemies alive : keep shooting (auto-aim on SW1) and kite around the centre
//  - room cleared  : open the chest, take a weapon (only into a free hand or to
//                    level up the one in hand), use the shrine / portal,
//                    otherwise walk out through the first open door
//  - stuck on a crate: side-step for a moment
integer bot_dx, bot_dy, bot_tx, bot_ty, bot_stuck = 0, bot_last_x = 0, bot_last_y = 0, bot_t = 0, bot_i, bot_s;
integer bot_px, bot_py;
reg     bot_have;
reg     bot_take_any = 0;     // demo: walk onto any weapon (swap it in)

task bot_step;
    begin
        bot_px = dut.u_game.px[0];
        bot_py = dut.u_game.py[0];
        bot_have = 0;
        btnc = 0;
        bot_tx = bot_px; bot_ty = bot_py;
        bot_t = bot_t + 1;
        if (!dut.u_game.room_clear) begin
            // fight: shoot and move around the middle of the room
            btnc = 1;
            // picture rooms have furniture in the middle: kite in a free strip instead
            if (dut.u_game.room_pic == 2) begin           // lecture hall: centre aisle
                bot_tx = 308;
                bot_ty = 300 + (((bot_t % 100) < 50) ? -60 : 60);
                // line up with the nearest enemy's row, so shots fly along the gap
                // between benches instead of into a bench edge
                bot_dy = 9999;
                for (bot_i = 0; bot_i < 8; bot_i = bot_i + 1)
                    if (dut.u_game.ealive[bot_i] && dut.u_game.espawn[bot_i] == 0 &&
                        ((dut.u_game.ey[bot_i] > bot_py) ? dut.u_game.ey[bot_i] - bot_py : bot_py - dut.u_game.ey[bot_i]) < bot_dy) begin
                        bot_dy = (dut.u_game.ey[bot_i] > bot_py) ? dut.u_game.ey[bot_i] - bot_py : bot_py - dut.u_game.ey[bot_i];
                        bot_ty = dut.u_game.ey[bot_i];
                    end
                if (bot_ty < 172) bot_ty = 172;
                if (bot_ty > 410) bot_ty = 410;
            end else if (dut.u_game.room_pic == 3 || dut.u_game.room_pic == 4) begin  // meeting / Common Room: the open strip in front
                bot_tx = 304 + (((bot_t % 160) < 80) ? -120 : 120);
                bot_ty = (dut.u_game.room_pic == 4) ? 404 : 392;
            end else begin
                bot_tx = 304 + (((bot_t % 160) < 80) ? -40 : 40);
                bot_ty = (dut.u_game.room_pic == 1 ? 272 : 224) + (((bot_t % 100) < 50) ? -40 : 40);
            end
            bot_have = 1;
        end else begin
            for (bot_i = 0; bot_i < 8; bot_i = bot_i + 1)
                if (!bot_have && dut.u_game.ialv[bot_i] &&
                    (dut.u_game.itype[bot_i] == 2 ||                                   // closed chest
                     dut.u_game.itype[bot_i] == 5 ||                                   // shrine
                     (dut.u_game.itype[bot_i] == 4 &&                                  // weapon we can use
                      (bot_take_any || dut.u_game.pw1[0] == 7 ||
                       dut.u_game.idata[bot_i][2:0] == (dut.u_game.pslot[0] ? dut.u_game.pw1[0] : dut.u_game.pw0[0]))))) begin
                    bot_tx = dut.u_game.ix[bot_i]; bot_ty = dut.u_game.iy[bot_i]; bot_have = 1;
                end
            for (bot_i = 0; bot_i < 8; bot_i = bot_i + 1)
                if (!bot_have && dut.u_game.ialv[bot_i] && dut.u_game.itype[bot_i] == 7) begin
                    bot_tx = dut.u_game.ix[bot_i]; bot_ty = dut.u_game.iy[bot_i]; bot_have = 1;
                end
            if (!bot_have) begin
                // first open door; go via the centre lines of the room
                bot_s = -1;
                for (bot_i = 3; bot_i >= 0; bot_i = bot_i - 1)
                    if (dut.u_game.door_state[2*bot_i +: 2] == 2) bot_s = bot_i;
                // picture rooms: prefer the front door
                if (dut.u_game.room_pic != 0 && dut.u_game.door_state[5:4] == 2) bot_s = 2;
                if (dut.u_game.room_pic != 0 && bot_s != 2 && bot_s >= 0) begin
                    // side doorways / back door of a picture room: line up with it, then walk out
                    bot_dy = (bot_s == 0) ? 178 :
                             (dut.u_game.room_pic == 1) ? ((bot_s == 1) ? 280 : 388) :
                             (dut.u_game.room_pic == 2) ? 328 : 408;
                    bot_dx = (bot_s == 0) ? 367 : (bot_s == 1) ? 560 : 40;
                    if (bot_s == 0) begin
                        if (bot_px < bot_dx - 3 || bot_px > bot_dx + 3) begin bot_tx = bot_dx; bot_ty = 400; end
                        else begin bot_tx = bot_dx; bot_ty = 0; end
                    end else if (bot_py < bot_dy - 3 || bot_py > bot_dy + 3) begin
                        bot_tx = bot_dx; bot_ty = bot_dy;
                    end else begin
                        bot_tx = (bot_s == 1) ? 640 : 0; bot_ty = bot_dy;
                    end
                end else if (bot_s == 2 && dut.u_game.room_pic == 8) begin
                    // computer lab: the laptop desk stands right in front of the door,
                    // so go down the left aisle, along the strip below that desk, then out
                    if (bot_py < 408) begin bot_tx = 216; bot_ty = 416; end
                    else if (bot_px < 300 || bot_px > 308) begin bot_tx = 304; bot_ty = 418; end
                    else begin bot_tx = 304; bot_ty = 470; end
                end else if (bot_s == 0 || bot_s == 2) begin
                    if (bot_px < 300 || bot_px > 308) begin bot_tx = 304; bot_ty = (dut.u_game.room_pic == 1) ? 272 : (dut.u_game.room_pic == 2) ? 380 :
                                                                                  (dut.u_game.room_pic == 3) ? 392 :
                                                                                  (dut.u_game.room_pic == 4) ? 404 : 224; end
                    else begin bot_tx = 304; bot_ty = (bot_s == 0) ? 0 : 470; end
                end else if (bot_s == 1 || bot_s == 3) begin
                    if (bot_py < 236 || bot_py > 244) begin bot_tx = (bot_px < 304) ? bot_px : bot_px; bot_ty = 240;
                        if (bot_px > 100 && bot_px < 540) bot_tx = 304; end
                    else begin bot_tx = (bot_s == 1) ? 640 : 0; bot_ty = 240; end
                end
            end
        end
        // walk toward the target
        btnr = (bot_tx > bot_px + 2); btnl = (bot_tx < bot_px - 2);
        btnd = (bot_ty > bot_py + 2); btnu = (bot_ty < bot_py - 2);
        if ((btnr || btnl || btnu || btnd) && bot_px == bot_last_x && bot_py == bot_last_y)
            bot_stuck = bot_stuck + 1;
        else if (bot_stuck < 12 || bot_stuck > 40)
            bot_stuck = 0;
        if (bot_stuck > 6) begin
            // side-step around the obstacle
            if (btnr || btnl) begin btnu = (bot_t % 120) < 60; btnd = !btnu; end
            else begin btnl = (bot_t % 120) < 60; btnr = !btnl; end
            bot_stuck = bot_stuck + 1;
        end
        bot_last_x = bot_px; bot_last_y = bot_py;
    end
endtask
