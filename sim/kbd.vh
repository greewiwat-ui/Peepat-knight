// kbd.vh: a small PS/2 keyboard model for the testbenches.
// Declares the two lines (ps2c, ps2d) and tasks to press / release keys using
// scan code set 2. The bit clock is much faster than a real keyboard (which is
// 10-16 kHz) to keep simulations short; the receiver only needs clean edges.
reg ps2c = 1, ps2d = 1;
localparam KB_HALF = 2000;     // ns per half bit

task kb_byte(input [7:0] d);
    integer kb_i;
    reg [10:0] kb_f;
    begin
        kb_f = {1'b1, ~(^d), d, 1'b0};          // stop, odd parity, data, start
        for (kb_i = 0; kb_i < 11; kb_i = kb_i + 1) begin
            ps2d = kb_f[kb_i];
            #KB_HALF ps2c = 0;                  // receiver samples on this edge
            #KB_HALF ps2c = 1;
        end
        ps2d = 1;
        #(KB_HALF * 4);
    end
endtask

// ext = 1 for extended (E0) keys such as the arrows
task kb_press(input ext, input [7:0] code);
    begin
        if (ext) kb_byte(8'hE0);
        kb_byte(code);
    end
endtask
task kb_release(input ext, input [7:0] code);
    begin
        if (ext) kb_byte(8'hE0);
        kb_byte(8'hF0);
        kb_byte(code);
    end
endtask
