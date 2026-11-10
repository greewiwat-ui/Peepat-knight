// audio_pwm: sound effects on the Nexys A7 mono audio jack.
//
// Each effect is a square wave (or noise) that starts at a pitch and slides:
//   half_period : clocks per half wave (25 MHz / (2 * f))
//   sweep       : added to half_period every millisecond (+ = pitch falls)
//   length      : duration in milliseconds
//   noise       : the wave is replaced by random bits (explosions)
//   arp         : the pitch jumps up every 60 ms (power-up fanfare)
// A new event replaces a lower-priority sound that is playing.
//
// The board's audio filter input (AUD_PWM) must be driven low or left
// floating (high impedance), never driven high. AUD_SD = 1 enables the amp.
module audio_pwm (
    input  wire clk,
    input  wire rst,
    input  wire ev_start, ev_shoot, ev_hit, ev_kill, ev_hurt, ev_clear, ev_over,
    input  wire ev_power, ev_boom, ev_open,
    output wire aud_pwm,
    output wire aud_sd
);
    localparam integer MS = 25_000;      // clocks per millisecond

    reg [17:0] half, base, cnt;
    reg signed [11:0] sweep;
    reg [9:0]  len;
    reg [2:0]  prio;
    reg [14:0] ms_cnt;
    reg [5:0]  arp_ms;
    reg        wave, noise, arp;
    reg [15:0] lfsr;

    task play(input [2:0] p, input [17:0] h, input signed [11:0] s, input [9:0] l, input nz, input ar);
        if (p >= prio || len == 0) begin
            prio <= p; half <= h; base <= h; sweep <= s; len <= l; cnt <= 0; ms_cnt <= 0;
            noise <= nz; arp <= ar; arp_ms <= 0;
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            half <= 0; base <= 0; cnt <= 0; sweep <= 0; len <= 0; prio <= 0; ms_cnt <= 0;
            wave <= 0; noise <= 0; arp <= 0; arp_ms <= 0; lfsr <= 16'h1;
        end else begin
            if      (ev_over)  play(3'd7, 18'd8_000,   12'sd250,  10'd700, 1'b0, 1'b0); // long falling tone
            else if (ev_power) play(3'd6, 18'd14_000,  12'sd0,    10'd360, 1'b0, 1'b1); // fanfare
            else if (ev_boom)  play(3'd5, 18'd600,     12'sd20,   10'd350, 1'b1, 1'b0); // explosion noise
            else if (ev_clear) play(3'd5, 18'd20_000, -12'sd70,   10'd180, 1'b0, 1'b0); // rising chirp
            else if (ev_open)  play(3'd5, 18'd9_000,   12'sd0,    10'd240, 1'b0, 1'b1); // chest chime
            else if (ev_start) play(3'd5, 18'd16_000, -12'sd40,   10'd250, 1'b0, 1'b0);
            else if (ev_hurt)  play(3'd4, 18'd80_000,  12'sd0,    10'd150, 1'b0, 1'b0); // low buzz
            else if (ev_kill)  play(3'd3, 18'd1_200,   12'sd30,   10'd110, 1'b1, 1'b0); // crunch
            else if (ev_hit)   play(3'd2, 18'd18_000,  12'sd200,  10'd40,  1'b0, 1'b0);
            else if (ev_shoot) play(3'd1, 18'd9_000,   12'sd300,  10'd35,  1'b0, 1'b0); // pew
            else if (len != 0) begin
                if (cnt >= half) begin
                    cnt  <= 0;
                    lfsr <= lfsr[0] ? ((lfsr >> 1) ^ 16'hB400) : (lfsr >> 1);
                    wave <= noise ? lfsr[0] : ~wave;
                end else cnt <= cnt + 1'b1;
                if (ms_cnt == MS - 1) begin
                    ms_cnt <= 0;
                    len    <= len - 1'b1;
                    if (len == 1) prio <= 0;
                    if (arp) begin
                        // every 60 ms jump up a step (major-ish arpeggio), then start again
                        if (arp_ms == 6'd59) begin
                            arp_ms <= 0;
                            half <= (half < 18'd7_000) ? base : half - {2'b0, half[17:2]};
                        end else arp_ms <= arp_ms + 1'b1;
                    end else if (sweep[11] && half < 18'd3_000 + {6'b0, -sweep})
                        half <= 18'd3_000;                         // rising sweeps stop at a high pitch
                    else
                        half <= half + {{6{sweep[11]}}, sweep};
                end else ms_cnt <= ms_cnt + 1'b1;
            end
        end
    end

    // volume: only let the wave through 1/4 of the time (fast PWM)
    reg [1:0] vol;
    always @(posedge clk) vol <= vol + 1'b1;
    wire out_high = (len != 0) && wave && (vol == 2'd0);

    assign aud_pwm = out_high ? 1'bz : 1'b0;
    assign aud_sd  = 1'b1;
endmodule
