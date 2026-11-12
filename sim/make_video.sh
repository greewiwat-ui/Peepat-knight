#!/usr/bin/env bash
# Record a gameplay video from the simulation (needs Verilator and ffmpeg).
# Output: docs/gameplay.mp4 and docs/gameplay.gif
set -e
cd "$(dirname "$0")/.."
rm -rf sim/video && mkdir -p sim/video
verilator --binary --timing -DSIM -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module tb_video -Isim --Mdir obj_vid sim/tb_video.v src/*.v -j 4 > /dev/null
./obj_vid/Vtb_video
# drop frames recorded during reset / cut off at the end
find sim/video -name '*.ppm' -size -900k -delete
ffmpeg -y -loglevel error -framerate 30 -pattern_type glob -i 'sim/video/*.ppm' \
    -c:v libx264 -pix_fmt yuv420p -crf 18 docs/gameplay.mp4
ffmpeg -y -loglevel error -framerate 30 -pattern_type glob -i 'sim/video/*.ppm' \
    -vf "fps=15,scale=480:-1:flags=neighbor,split[a][b];[a]palettegen[p];[b][p]paletteuse" docs/gameplay.gif
# transformation demo
rm -rf sim/video && mkdir -p sim/video
./obj_vid/Vtb_video +forms
find sim/video -name '*.ppm' -size -900k -delete
ffmpeg -y -loglevel error -framerate 30 -pattern_type glob -i 'sim/video/*.ppm' \
    -c:v libx264 -pix_fmt yuv420p -crf 18 docs/transform.mp4
ffmpeg -y -loglevel error -framerate 30 -pattern_type glob -i 'sim/video/*.ppm' \
    -vf "fps=15,scale=480:-1:flags=neighbor,split[a][b];[a]palettegen[p];[b][p]paletteuse" docs/transform.gif
echo "wrote docs/gameplay.* and docs/transform.*"
