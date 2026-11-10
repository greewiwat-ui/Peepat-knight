# Silicon Knight

A 1–2 player top-down dungeon shooter for the **Digilent Nexys A7-100T**, written in Verilog.
CPE222 Digital Electronics and Logic Design — Final Project.

Fight through rooms of slimes, eyes and brutes. Clear every enemy to open the exit door,
walk through it, and a new random room appears. The game gets harder every room.

![gameplay](docs/gameplay.gif)

*Gameplay recorded from the simulation (`sim/make_video.sh`): a scripted player with auto-aim
clears rooms 1–3 and fights in room 4. Full-quality video: `docs/gameplay.mp4`.*

| Title | Room 1 | Room 2 (random crates) |
| --- | --- | --- |
| ![title](docs/title.png) | ![room 1](docs/room1.png) | ![room 2](docs/room2.png) |
| **2-player** | **Room cleared** | **Game over** |
| ![2P](docs/two_player.png) | ![clear](docs/room_clear.png) | ![game over](docs/game_over.png) |

*These pictures were produced by the simulation: the testbench records the VGA pins and
`sim/vga_to_png.py` rebuilds the image from the HSYNC/VSYNC timing.*

---

## Controls

| Control | Action |
| --- | --- |
| **SW0 = 0** | 1-player mode on the board buttons |
| **SW0 = 1** | 2-player mode with two PS2 gamepads (set before pressing start) |
| **SW1** | Auto-aim on / off (bullets fly at the nearest enemy) |
| **SW15** | Pause |
| **BTNU / BTND / BTNL / BTNR** | Move (1-player) |
| **BTNC** | Start / shoot (1-player) |
| Gamepad D-pad or left stick | Move (2-player) |
| Gamepad ✕, □ or R1 | Shoot |
| Gamepad ○ or L1 | Dash (fast and invincible for a moment) |
| Gamepad START | Start |
| **CPU_RESET** | Reset everything |

## Board outputs

| Output | Shows |
| --- | --- |
| VGA (640×480 @ 60 Hz) | The game |
| 7-segment, left 4 digits | Score |
| 7-segment, right 4 digits | Room number |
| LED8–LED13 | Player 1 HP |
| LED2–LED7 | Player 2 HP (2-player mode) |
| LED0, LED1, LED15 | Mirror SW0, SW1, SW15 |
| RGB LED16 | Blue = title, red = doors locked, green = room cleared |
| Audio jack | Sound effects (shoot, hit, kill, hurt, room clear, game over) |

## Game rules

- Room *n* has *n + 2* enemies (at most 8). The first room is empty of crates; later rooms use
  one of 7 crate layouts picked by an LFSR.
- **Slime** (green) chases you. **Eye** (purple) moves slowly and shoots at you (from room 2).
  **Brute** (red) is slow but takes 4 hits (from room 4).
- Touching an enemy or its bullet costs 1 heart and gives 1 second of invincibility.
- Score: +1 per enemy, +5 per room cleared. The high score is kept until reset.
- Enemies that get stuck behind crates follow the wall until they find a way around.
- 2-player: enemies split their attention between the two knights. A fallen partner comes back
  with 2 hearts in the next room. The game ends when both are down.

---

## Building

### Vivado (batch)

```
vivado -mode batch -source build.tcl
```

This creates `build/silicon_knight.bit`, plus `build/utilization.rpt` and `build/timing.rpt`.
Program the board with Hardware Manager (Open Target → Program Device).

### Vivado (GUI project)

1. Create a new RTL project, part **xc7a100tcsg324-1**.
2. Add every file in `src/` as design sources (top module: `top`).
3. Add `constraints/nexys_a7_100t.xdc` as the constraint file.
4. Generate Bitstream, then program the board.

No IP cores are needed: the 25 MHz pixel clock comes from an `MMCME2_BASE` primitive
instantiated directly in `src/clk_gen.v`.

## Wiring the PS2 gamepads (2-player mode)

Each pad uses the **top row of a Pmod port**. Pad A → **JA**, pad B → **JB**.
Use a pad or wireless receiver that runs at **3.3 V** (the Nexys A7 I/O is 3.3 V only).

| Pmod pin | Signal | PS2 connector pin |
| --- | --- | --- |
| 1 | ATT (attention) | 6 |
| 2 | CMD (command) | 2 |
| 3 | DAT (data, internal pull-up enabled) | 1 |
| 4 | CLK | 7 |
| 5 | GND | 4 |
| 6 | VCC 3.3 V | 5 |

Leave PS2 pin 3 (rumble motor power) and pin 9 (ACK) unconnected. Wire colours differ between
pads and receivers — follow the labels or pin numbers, not the colours.

---

## Simulation

```
sim/run_all.sh
```

| Testbench | What it checks |
| --- | --- |
| `sim/tb_vga_sync.v` | 800 clocks per line, 525 lines, 640 visible pixels, sync pulse widths |
| `sim/tb_ps2_controller.v` | Poll command bytes, button decoding, analog stick, unplugged pad, against a pad model |
| `sim/tb_enemy_ai.v` | A slime trapped behind a crate wall finds its way around it |
| `sim/tb_top.v` | Whole system: title → start → clear room 1 → door opens → room 2; 2-player start (`+twoplayer`); losing all HP → game over → title (`+gameover`). Saves frames to `sim/out/` |

The full-game test is built with Verilator (`--binary --timing`); Icarus Verilog also works
but is about 100× slower for whole frames.

---

## How it works

![module diagram](docs/module_diagram.png)

**One clock.** `clk_gen` turns the 100 MHz board clock into 25 MHz with the MMCM, and the
whole design runs on it: one VGA pixel per clock.

**Racing the beam.** There is no frame buffer. For every pixel, `vga_renderer` works out
the colour on the spot: it asks `room_map` which tile is under the pixel, checks whether the
pixel is inside any of the 2 players, 8 enemies or 24 bullets, looks up the sprite and font
ROMs, and picks the top layer.

**Updates in vertical blanking.** `game_core` only changes the game state during the
45 blank lines after each frame (36,000 clocks). A sequencer visits every object in turn —
spawn → players → player bullets → enemies → enemy bullets → room logic — using a few clocks
each, under 1,000 clocks in total. Because nothing moves while the picture is drawn, there is
no tearing.

**One shared wall checker.** To move an object the sequencer puts the new position in a
register; on the next clock four `room_map` lookups test the corners of its hitbox. X and Y
are tried separately, so characters slide along walls instead of sticking.

**Game state machine** (`game_core.state`):

```
TITLE --BTNC--> PLAY --all players down--> GAME OVER --BTNC--> TITLE
                 |  ^
      room clear |  | walk through door: new room (LFSR picks layout + wave)
                 v  |
            door open
```

| File | Role |
| --- | --- |
| `src/top.v` | Connects every module to the board pins |
| `src/clk_gen.v` | 100 → 25 MHz (MMCM) and reset synchroniser |
| `src/vga_sync.v` | 640×480 @ 60 Hz timing, `frame_tick` at the start of vblank |
| `src/debouncer.v` | Button synchroniser + 10 ms debounce |
| `src/ps2_controller.v` | Reads one PS2 gamepad (SPI mode 3, 125 kHz) |
| `src/input_mux.v` | SW0 selects board buttons or gamepads |
| `src/lfsr.v` | 16-bit Galois LFSR for random rooms and enemies |
| `src/room_map.v` | Tile type at any (tx, ty) for the 8 room layouts |
| `src/game_core.v` | All game rules and objects, update sequencer, scoring (BCD) |
| `src/vga_renderer.v` | Pixel colour: tiles, sprites, bullets, text |
| `src/sprite_rom.v` | 4 sprites, 16×16, 2 bits per pixel (generated) |
| `src/font_rom.v` | 5×7 font in 8×8 cells (generated) |
| `src/seg7_driver.v` | 8-digit multiplexed 7-segment display |
| `src/led_ctrl.v` | HP bars and status LEDs |
| `src/audio_pwm.v` | Sliding square-wave sound effects |
| `tools/gen_assets.py` | Turns the ASCII-art sprites and font into `sprite_rom.v` / `font_rom.v` |

To change a sprite, edit the ASCII art in `tools/gen_assets.py` and run
`python3 tools/gen_assets.py`.

---

## References

- Digilent, *Nexys A7 Reference Manual* and *Nexys-A7-100T-Master.xdc* — board pins, VGA, audio, Pmod.
- VESA 640×480 @ 60 Hz timing — line and frame timing values.
- PlayStation 2 controller protocol write-ups (e.g. the Curious Inventor PS2 controller guide) —
  poll command and button bytes.
- Xilinx UG472 *7 Series Clocking Resources* — `MMCME2_BASE` settings.
- *Soul Knight* (ChillyRoom) — game-design inspiration only; no code or art was taken.
- Development assistance: parts of the source code and testbenches were drafted with an AI
  assistant (Claude, Anthropic) and then reviewed, tested and modified by the team.
