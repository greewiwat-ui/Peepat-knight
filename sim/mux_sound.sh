#!/usr/bin/env bash
# Add the game sound to a finished clip: mux_sound.sh SCENE FIRST LAST CLIPNAME
cd "$(dirname "$0")/.."
mkdir -p demo_out/silent demo_out/with_sound
[ -f demo_out/silent/$4.mp4 ] || cp demo_out/$4.mp4 demo_out/silent/$4.mp4
python3 tools/demo_sound.py sim/demo/$1/sound.txt $2 $3 /tmp/$4.wav
ffmpeg -y -loglevel error -i demo_out/silent/$4.mp4 -i /tmp/$4.wav -map 0:v -map 1:a -c:v copy \
    -c:a aac -b:a 160k -shortest demo_out/with_sound/$4.mp4
echo "$(date +%T) sound clip $4 done" >> demo_out/progress.txt
