// led_ctrl: board LEDs.
//   LED0, LED1, LED2 : mirror SW0 (2-player), SW1 (auto-aim), SW2 (pause)
//   LED3..LED7       : Player 1 energy as a bar (0..200 -> 0..5 LEDs)
//   LED8..LED13      : Player 1 HP bar
//   LED15            : mirrors SW15 (weapon swap)
//   RGB LED16        : blue = title, red = enemies left, green = room cleared,
//                      purple = game over. Dimmed to 1/8 brightness with PWM.
//   RGB LED17        : flashes white with the screen flash (power-ups, explosions)
module led_ctrl (
    input  wire        clk,
    input  wire [1:0]  state,
    input  wire        room_clear,
    input  wire        sw0, sw1, sw2, sw15,
    input  wire [2:0]  hp1,
    input  wire [7:0]  en1,
    input  wire [3:0]  flash,
    output wire [15:0] led,
    output wire        led16_r, led16_g, led16_b,
    output wire        led17_r, led17_g, led17_b
);
    // thermometer code: hp = 3 -> 000111
    function [5:0] bar(input [2:0] hp);
        bar = (6'b111111 >> (3'd6 - (hp > 3'd6 ? 3'd6 : hp)));
    endfunction
    wire [4:0] ebar = (en1 >= 8'd200) ? 5'b11111 : (en1 >= 8'd160) ? 5'b01111 : (en1 >= 8'd120) ? 5'b00111 :
                      (en1 >= 8'd80) ? 5'b00011 : (en1 >= 8'd40) ? 5'b00001 : 5'b0;

    wire playing = (state == 2'd1);
    assign led = {sw15, 1'b0, playing ? bar(hp1) : 6'b0, playing ? ebar : 5'b0, sw2, sw1, sw0};

    reg [2:0] pwm;
    always @(posedge clk) pwm <= pwm + 1'b1;
    wire on = (pwm == 3'd0);

    assign led16_r = on & ((playing && !room_clear) || state == 2'd2);
    assign led16_g = on & (playing && room_clear);
    assign led16_b = on & (state == 2'd0 || state == 2'd2);
    assign led17_r = on & (flash != 0);
    assign led17_g = on & (flash != 0);
    assign led17_b = on & (flash != 0);
endmodule
