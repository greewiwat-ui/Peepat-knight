// ps2_controller: polls one PlayStation 2 gamepad over its SPI-like bus.
//
// Bus (SPI mode 3, LSB first):
//   ATT  (attention / chip select, active low)   FPGA -> pad
//   CMD  (command, MOSI)                         FPGA -> pad
//   DAT  (data, MISO, open drain: needs pull-up) pad  -> FPGA
//   CLK  (idle high, data sampled on rising edge) FPGA -> pad
//
// Every POLL_CYCLES we send the 9-byte poll packet 01 42 00 00 00 00 00 00 00.
// The pad answers:  byte1 = mode id (0x41 digital, 0x73 analog), byte2 = 0x5A,
//   byte3 = SELECT L3 R3 START UP RIGHT DOWN LEFT    (bit0..bit7, 0 = pressed)
//   byte4 = L2 R2 L1 R1 TRIANGLE CIRCLE CROSS SQUARE (bit0..bit7, 0 = pressed)
//   byte5..8 = right X, right Y, left X, left Y (analog mode only, 0x80 = centre)
module ps2_controller #(
    parameter integer HALF_BIT    = 100,      // 25 MHz / (2*100) = 125 kHz bus clock
    parameter integer GAP_CYCLES  = 500,      // 20 us between bytes
    parameter integer POLL_CYCLES = 400_000   // 16 ms between polls (~60 Hz)
) (
    input  wire       clk,
    input  wire       rst,
    // pad pins
    output reg        att,
    output reg        cmd,
    output reg        sclk,
    input  wire       dat,
    // decoded controls, active high: {swap, dash, fire, right, left, down, up}
    output reg  [6:0] ctrl,
    output reg        start,
    output reg        connected
);
    localparam S_IDLE = 3'd0, S_ATT = 3'd1, S_LOW = 3'd2, S_HIGH = 3'd3,
               S_GAP  = 3'd4, S_DONE = 3'd5;

    reg [2:0]  state;
    reg [18:0] timer;
    reg [3:0]  byte_idx;    // 0..8
    reg [2:0]  bit_idx;     // 0..7
    reg [7:0]  tx, rx;
    reg [7:0]  r_id, r_ack, r_b3, r_b4, r_lx, r_ly;
    reg [1:0]  dat_sync;

    // command byte for each position of the packet
    function [7:0] cmd_byte(input [3:0] i);
        case (i)
            4'd0:    cmd_byte = 8'h01;
            4'd1:    cmd_byte = 8'h42;
            default: cmd_byte = 8'h00;
        endcase
    endfunction

    always @(posedge clk) begin
        dat_sync <= {dat_sync[0], dat};
        if (rst) begin
            state <= S_IDLE; timer <= 0;
            att <= 1'b1; cmd <= 1'b1; sclk <= 1'b1;
            ctrl <= 7'b0; start <= 1'b0; connected <= 1'b0;
        end else begin
            case (state)
            S_IDLE: begin                       // wait between polls
                att <= 1'b1; sclk <= 1'b1;
                if (timer >= POLL_CYCLES) begin
                    timer <= 0; att <= 1'b0; byte_idx <= 0; state <= S_ATT;
                end else timer <= timer + 1'b1;
            end
            S_ATT, S_GAP: begin                 // settle before each byte
                if (timer >= GAP_CYCLES) begin
                    timer   <= 0;
                    tx      <= cmd_byte(byte_idx);
                    bit_idx <= 0;
                    state   <= S_LOW;
                end else timer <= timer + 1'b1;
            end
            S_LOW: begin                        // clock low: put next CMD bit out
                sclk <= 1'b0;
                cmd  <= tx[bit_idx];
                if (timer >= HALF_BIT - 1) begin timer <= 0; state <= S_HIGH; end
                else timer <= timer + 1'b1;
            end
            S_HIGH: begin                       // clock high: sample DAT
                sclk <= 1'b1;
                if (timer == 0) rx[bit_idx] <= dat_sync[1];
                if (timer >= HALF_BIT - 1) begin
                    timer <= 0;
                    if (bit_idx == 3'd7) begin
                        // byte finished: store it
                        case (byte_idx)
                            4'd1: r_id  <= rx;
                            4'd2: r_ack <= rx;
                            4'd3: r_b3  <= rx;
                            4'd4: r_b4  <= rx;
                            4'd7: r_lx  <= rx;
                            4'd8: r_ly  <= rx;
                            default: ;
                        endcase
                        cmd <= 1'b1;
                        if (byte_idx == 4'd8) state <= S_DONE;
                        else begin byte_idx <= byte_idx + 1'b1; state <= S_GAP; end
                    end else begin
                        bit_idx <= bit_idx + 1'b1;
                        state   <= S_LOW;
                    end
                end else timer <= timer + 1'b1;
            end
            S_DONE: begin                       // decode the answer
                att <= 1'b1;
                connected <= (r_ack == 8'h5A);
                if (r_ack == 8'h5A) begin
                    // D-pad (or left stick in analog mode)
                    ctrl[0] <= ~r_b3[4] | ((r_id == 8'h73) && (r_ly < 8'h40)); // up
                    ctrl[1] <= ~r_b3[6] | ((r_id == 8'h73) && (r_ly > 8'hC0)); // down
                    ctrl[2] <= ~r_b3[7] | ((r_id == 8'h73) && (r_lx < 8'h40)); // left
                    ctrl[3] <= ~r_b3[5] | ((r_id == 8'h73) && (r_lx > 8'hC0)); // right
                    ctrl[4] <= ~r_b4[6] | ~r_b4[7] | ~r_b4[3];  // fire: CROSS, SQUARE or R1
                    ctrl[5] <= ~r_b4[5] | ~r_b4[2];             // dash: CIRCLE or L1
                    ctrl[6] <= ~r_b4[4];                        // swap weapon: TRIANGLE
                    start   <= ~r_b3[3];                        // START
                end else begin
                    ctrl  <= 7'b0;
                    start <= 1'b0;
                end
                timer <= 0;
                state <= S_IDLE;
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
