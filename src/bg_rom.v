// bg_rom: the drawn backgrounds of the picture rooms.
// Each picture is 320 x 240 pixels, 5 bits each (index into its 32-colour
// rooms_palette), shown at 2x. Eight pictures = 614,400 x 5 bits = 3.1 Mbit,
// which Vivado puts in block RAM (about 95 of the 135 RAMB36 on the Artix-7 100T). The read is
// registered: the pixel comes out one clock after the address, which lines up
// with the renderer's stage A -> B.
//
// The data file is made by tools/gen_room.py. In Vivado it must be part of the
// project (build.tcl does this; in the GUI add src/rooms_bg.mem as a design source).
module bg_rom (
    input  wire        clk,
    input  wire [3:0]  pic,      // 1..8
    input  wire [8:0]  px,       // 0..319
    input  wire [7:0]  py,       // 0..239
    output reg  [4:0]  q
);
    localparam integer NPIX = 76800;           // 320 * 240
    reg [4:0] mem [0:8*NPIX-1];
`ifdef SIM
    initial $readmemh("src/rooms_bg.mem", mem);
`else
    initial $readmemh("rooms_bg.mem", mem);
`endif
    // address = (pic - 1) * 76800 + py * 320 + px   (320 = 256 + 64)
    reg  [19:0] base;      // 20 bits: 7 pictures go past 2^19
    always @* case (pic)
        4'd2:    base = 20'd76800;
        4'd3:    base = 20'd153600;
        4'd4:    base = 20'd230400;
        4'd5:    base = 20'd307200;     // boss arena
        4'd6:    base = 20'd384000;     // outdoor field (S14, concert stage)
        4'd7:    base = 20'd460800;     // 1114 Exploration Room
        4'd8:    base = 20'd537600;     // computer lab
        default: base = 20'd0;
    endcase
    wire [19:0] addr = base + {4'b0, py, 8'b0} + {6'b0, py, 6'b0} + {11'b0, px};
    always @(posedge clk) q <= mem[addr];
endmodule
