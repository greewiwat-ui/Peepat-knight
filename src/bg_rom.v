// bg_rom: the drawn backgrounds of the picture rooms.
// Each picture is 320 x 240 pixels, 4 bits each (index into rooms_palette),
// shown at 2x. Three pictures = 230,400 x 4 bits = 922 kbit, which Vivado puts
// in block RAM (about 27 of the 135 RAMB36 on the Artix-7 100T). The read is
// registered: the pixel comes out one clock after the address, which lines up
// with the renderer's stage A -> B.
//
// The data file is made by tools/gen_room.py. In Vivado it must be part of the
// project (build.tcl does this; in the GUI add src/rooms_bg.mem as a design source).
module bg_rom (
    input  wire        clk,
    input  wire [1:0]  pic,      // 1, 2 or 3
    input  wire [8:0]  px,       // 0..319
    input  wire [7:0]  py,       // 0..239
    output reg  [3:0]  q
);
    localparam integer NPIX = 76800;           // 320 * 240
    reg [3:0] mem [0:3*NPIX-1];
`ifdef SIM
    initial $readmemh("src/rooms_bg.mem", mem);
`else
    initial $readmemh("rooms_bg.mem", mem);
`endif
    // address = (pic - 1) * 76800 + py * 320 + px   (320 = 256 + 64)
    wire [17:0] base = (pic == 2'd3) ? 18'd153600 : (pic == 2'd2) ? 18'd76800 : 18'd0;
    wire [17:0] addr = base + {2'b0, py, 8'b0} + {4'b0, py, 6'b0} + {9'b0, px};
    always @(posedge clk) q <= mem[addr];
endmodule
