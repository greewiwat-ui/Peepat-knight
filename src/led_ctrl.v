// led_ctrl: board LEDs.
//   LED0, LED1   : mirror SW0 (2-player) and SW1 (auto-aim)
//   LED2..LED7   : Player 2 HP bar (2-player mode)
//   LED8..LED13  : Player 1 HP bar
//   LED15        : mirrors SW15 (pause)
//   RGB LED16    : blue = title, red = doors locked, green = room cleared,
//                  purple = game over. Dimmed to 1/8 brightness with PWM.
module led_ctrl (
    input  wire        clk,
    input  wire [1:0]  state,
    input  wire        room_clear,
    input  wire        sw0, sw1, sw15,
    input  wire        two_p,
    input  wire [2:0]  hp1, hp2,
    output wire [15:0] led,
    output wire        led16_r, led16_g, led16_b
);
    // thermometer code: hp = 3 -> 000111
    function [5:0] bar(input [2:0] hp);
        bar = (6'b111111 >> (3'd6 - (hp > 3'd6 ? 3'd6 : hp)));
    endfunction

    wire [5:0] bar1 = (state == 2'd1) ? bar(hp1) : 6'b0;
    wire [5:0] bar2 = (state == 2'd1 && two_p) ? bar(hp2) : 6'b0;

    assign led = {sw15, 1'b0, bar1, bar2, sw1, sw0};

    reg [2:0] pwm;
    always @(posedge clk) pwm <= pwm + 1'b1;
    wire on = (pwm == 3'd0);

    assign led16_r = on & ((state == 2'd1 && !room_clear) || state == 2'd2);
    assign led16_g = on & (state == 2'd1 && room_clear);
    assign led16_b = on & (state == 2'd0 || state == 2'd2);
endmodule
