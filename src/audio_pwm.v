// audio_pwm: square-wave sound effects on the Nexys A7 mono audio jack.
//
// Each effect is a tone that starts at a pitch and slides up or down:
//   half_period : clocks per half wave (25 MHz / (2 * f))
//   sweep       : added to half_period every millisecond (+ = pitch falls)
//   length      : duration in milliseconds
// A new event replaces a lower-priority sound that is playing.
//
// The board's audio filter input (AUD_PWM) must be driven low or left
// floating (high impedance), never driven high. AUD_SD = 1 enables the amp.
module audio_pwm (
    input  wire clk,
    input  wire rst,
    input  wire ev_start, ev_shoot, ev_hit, ev_kill, ev_hurt, ev_clear, ev_over,
    output wire aud_pwm,
    output wire aud_sd
);
    localparam integer MS = 25_000;      // clocks per millisecond

    reg [17:0] half, cnt;
    reg signed [11:0] sweep;
    reg [9:0]  len;                      // ms left
    reg [2:0]  prio;                     // priority of the current sound
    reg [14:0] ms_cnt;
    reg        wave;

    // load a sound if it is at least as important as the one playing
    task play(input [2:0] p, input [17:0] h, input signed [11:0] s, input [9:0] l);
        if (p >= prio || len == 0) begin
            prio <= p; half <= h; sweep <= s; len <= l; cnt <= 0; ms_cnt <= 0;
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            half <= 0; cnt <= 0; sweep <= 0; len <= 0; prio <= 0; ms_cnt <= 0; wave <= 0;
        end else begin
            // ---- events (highest priority last so it wins) ----
            if      (ev_over)  play(3'd6, 18'd8_000,   12'sd250,  10'd700); // long falling tone
            else if (ev_clear) play(3'd5, 18'd20_000, -12'sd70,   10'd180); // rising chirp
            else if (ev_start) play(3'd5, 18'd16_000, -12'sd40,   10'd250);
            else if (ev_hurt)  play(3'd4, 18'd80_000,  12'sd0,    10'd150); // low buzz
            else if (ev_kill)  play(3'd3, 18'd25_000,  12'sd400,  10'd90);  // pop
            else if (ev_hit)   play(3'd2, 18'd18_000,  12'sd200,  10'd40);
            else if (ev_shoot) play(3'd1, 18'd9_000,   12'sd300,  10'd35);  // pew
            else if (len != 0) begin
                // ---- square wave ----
                if (cnt >= half) begin cnt <= 0; wave <= ~wave; end
                else cnt <= cnt + 1'b1;
                // ---- once per millisecond: slide the pitch, count down ----
                if (ms_cnt == MS - 1) begin
                    ms_cnt <= 0;
                    len    <= len - 1'b1;
                    if (len == 1) prio <= 0;
                    // rising sweeps stop at a high pitch instead of wrapping
                    if (sweep[11] && half < 18'd3_000 + {6'b0, -sweep}) half <= 18'd3_000;
                    else half <= half + {{6{sweep[11]}}, sweep};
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
