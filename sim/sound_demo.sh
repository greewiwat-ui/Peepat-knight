#!/usr/bin/env bash
# Re-run the demo scenes for their sound events only (+nohex: no pictures written).
# The run is cycle-for-cycle the same as the picture run, so log2.txt must equal log.txt.
cd "$(dirname "$0")/.."
BIN=${BIN:-./obj_demo4/Vtb_demo}
run() { $BIN +scene=$1 +nohex > sim/demo/$1.sound.out 2>&1; echo "$(date +%T) sound $1 done" >> demo_out/progress.txt; }
if [ "$1" = A ]; then run main; run pause; else run weapons; run rooms; run coop; run boss; run over; fi
