"""Sound track for a demo clip: replays the sound events logged by sim/tb_demo.v
(sim/demo/<scene>/sound.txt: "<game frame while recording> <event bits>") through a
model of src/audio_pwm.v, in real time (60 game frames per second).

usage: demo_sound.py SOUND_TXT FIRST LAST OUT.wav
  FIRST/LAST  the clip's frame range at 30 fps (as for demo_overlay.py); 2 s of
              silence are added at the end for the held last frame
"""
import sys, wave
import numpy as np

CLK = 25_000_000
SR = 48_000
# bit: (priority, half period, sweep, length ms, noise, arp)   -- as in audio_pwm.v
EV = {
    6: (7, 8_000, 250, 700, 0, 0),      # over
    7: (6, 14_000, 0, 360, 0, 1),       # power
    8: (5, 600, 20, 350, 1, 0),         # boom
    5: (5, 20_000, -70, 180, 0, 0),     # clear
    9: (5, 9_000, 0, 240, 0, 1),        # open
    0: (5, 16_000, -40, 250, 0, 0),     # start
    4: (4, 80_000, 0, 150, 0, 0),       # hurt
    3: (3, 1_200, 30, 110, 1, 0),       # kill
    2: (2, 18_000, 200, 40, 0, 0),      # hit
    1: (1, 9_000, 300, 35, 0, 0),       # shoot
}
ORDER = [6, 7, 8, 5, 9, 0, 4, 3, 2, 1]   # the if / else-if order in audio_pwm.v


def main():
    src, first, last, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    events = {}
    for line in open(src):
        p = line.split()
        if len(p) == 2:
            events[int(p[0])] = int(p[1], 16)
    t0 = first / 30.0
    dur = (last - first) / 30.0
    n_ms = int(dur * 1000)
    # events by millisecond of the clip: game frame f (logged at the tick that ends it)
    # is shown in video frame (f - 2) / 2, i.e. at (f - 2) / 60 s
    ev_ms = {}
    for f, bits in events.items():
        t = (f - 2) / 60.0 - t0
        if 0 <= t < dur:
            ev_ms.setdefault(int(t * 1000), 0)
            ev_ms[int(t * 1000)] |= bits
    half = base = 0; sweep = 0; ln = 0; prio = 0; noise = arp = 0; arp_ms = 0
    wave_v = 0; lfsr = 1; phase = 0.0
    spm = SR // 1000
    buf = np.zeros(n_ms * spm + 2 * SR, np.float32)
    for ms in range(n_ms):
        bits = ev_ms.get(ms, 0)
        if bits:
            # the hardware takes one event per clock in this order; the highest wins
            for b in reversed(ORDER):
                if bits >> b & 1:
                    p, h, s, l, nz, ar = EV[b]
                    if p >= prio or ln == 0:
                        prio, half, base, sweep, ln, noise, arp, arp_ms = p, h, h, s, l, nz, ar, 0
                        phase = 0.0
        if ln == 0:
            continue
        # one millisecond of the wave: it flips every `half` clocks
        step = (CLK / 1000.0) / spm          # clocks per sample
        for k in range(spm):
            phase += step
            while phase >= half + 1:
                phase -= half + 1
                if noise:
                    wave_v = lfsr & 1
                    lfsr = (lfsr >> 1) ^ 0xB400 if lfsr & 1 else lfsr >> 1
                else:
                    wave_v ^= 1
            buf[ms * spm + k] = 1.0 if wave_v else -1.0
        # per-millisecond updates
        ln -= 1
        if ln == 0:
            prio = 0
        if arp:
            if arp_ms == 59:
                arp_ms = 0
                half = base if half < 7_000 else half - (half >> 2)
            else:
                arp_ms += 1
        elif sweep < 0 and half < 3_000 - sweep:
            half = 3_000
        else:
            half = max(1, half + sweep)
    # the board's filter: soften the square edges a little, then set the level
    k = np.ones(6, np.float32) / 6
    buf = np.convolve(buf, k, mode="same") * 0.25
    pcm = (np.clip(buf, -1, 1) * 32767).astype(np.int16)
    with wave.open(out, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(pcm.tobytes())


if __name__ == "__main__":
    main()
