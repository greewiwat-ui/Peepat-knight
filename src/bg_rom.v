// bg_rom: the drawn background of the picture room.
// 320 x 240 pixels, 4 bits each (index into room1_palette), shown at 2x.
// 76,800 x 4 bits = 307 kbit, which Vivado puts in block RAM (about 9 of the
// 135 RAMB36 on the Artix-7 100T). The read is registered: the pixel comes out
// one clock after the address, which lines up with the renderer's stage A -> B.
//
// The data file is made by tools/gen_room.py. In Vivado it must be part of the
// project (build.tcl does this; in the GUI add src/room1_bg.mem as a design source).
module bg_rom (
    input  wire        clk,
    input  wire [8:0]  px,       // 0..319
    input  wire [7:0]  py,       // 0..239
    output reg  [3:0]  q
);
    reg [3:0] mem [0:76799];
`ifdef SIM
    initial $readmemh("src/room1_bg.mem", mem);
`else
    initial $readmemh("room1_bg.mem", mem);
`endif
    // address = py * 320 + px  (320 = 256 + 64)
    wire [16:0] addr = {1'b0, py, 8'b0} + {3'b0, py, 6'b0} + {8'b0, px};
    always @(posedge clk) q <= mem[addr];
endmodule
