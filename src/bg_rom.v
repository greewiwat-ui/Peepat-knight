// bg_rom: the drawn backgrounds of the picture rooms.
// Each picture is 320 x 240 pixels, 5 bits each (index into its 32-colour
// rooms_palette), shown at 2x. Six pictures = 460,800 x 5 bits = 2.3 Mbit,
// which Vivado puts in block RAM (about 68 of the 135 RAMB36 on the Artix-7 100T). The read is
// registered: the pixel comes out one clock after the address, which lines up
// with the renderer's stage A -> B.
//
// The data file is made by tools/gen_room.py. In Vivado it must be part of the
// project (build.tcl does this; in the GUI add src/rooms_bg.mem as a design source).
module bg_rom (
    input  wire        clk,
    input  wire [2:0]  pic,      // 1..6
    input  wire [8:0]  px,       // 0..319
    input  wire [7:0]  py,       // 0..239
    output reg  [4:0]  q
);
    localparam integer NPIX = 76800;           // 320 * 240
    reg [4:0] mem [0:6*NPIX-1];
`ifdef SIM
    initial $readmemh("src/rooms_bg.mem", mem);
`else
    initial $readmemh("rooms_bg.mem", mem);
`endif
    // address = (pic - 1) * 76800 + py * 320 + px   (320 = 256 + 64)
    reg  [18:0] base;
    always @* case (pic)
        3'd2:    base = 19'd76800;
        3'd3:    base = 19'd153600;
        3'd4:    base = 19'd230400;
        3'd5:    base = 19'd307200;     // boss arena
        3'd6:    base = 19'd384000;     // outdoor field (S14, concert stage)
        default: base = 19'd0;
    endcase
    wire [18:0] addr = base + {3'b0, py, 8'b0} + {5'b0, py, 6'b0} + {10'b0, px};
    always @(posedge clk) q <= mem[addr];
endmodule
