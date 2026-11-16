# Peepat Knight -- Vivado batch build (non-project mode)
# Usage, from the project folder:
#   vivado -mode batch -source build.tcl
# Output: build/peepat_knight.bit (+ utilization and timing reports)

set part xc7a100tcsg324-1
file mkdir build

read_verilog [glob src/*.v]
read_mem     [glob src/*.mem]
read_xdc constraints/nexys_a7_100t.xdc

synth_design -top top -part $part
opt_design
place_design
route_design

report_utilization    -file build/utilization.rpt
report_timing_summary -file build/timing.rpt
write_bitstream -force build/peepat_knight.bit
puts "Done: build/peepat_knight.bit"
