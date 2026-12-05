# hdmi720_impl.tcl - synth already completed for design_1_wrapper; this enables
# board.xdc (it was left disabled by the Linux framebuffer build) and re-runs
# implementation through write_bitstream.

open_project C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr

set bd [get_files -quiet *constraints/board.xdc]
if {$bd eq ""} { set bd [get_files -quiet *board.xdc] }
puts "BOARD_XDC=$bd"
set_property is_enabled true $bd
set_property used_in_synthesis true $bd
set_property used_in_implementation true $bd
foreach x [get_files -quiet *fb_hdmi.xdc] { set_property is_enabled false $x }
puts "CONSTRAINTS_ENABLED"

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL_PROGRESS=[get_property PROGRESS [get_runs impl_1]]"
puts "TIMING: WNS=[get_property STATS.WNS [get_runs impl_1]] WHS=[get_property STATS.WHS [get_runs impl_1]]"

set bit [get_property DIRECTORY [get_runs impl_1]]/design_1_wrapper.bit
if {[file exists $bit]} { puts "BITSTREAM: $bit [file size $bit]" } else { puts "BITSTREAM_MISSING" }
puts "ALL_DONE"
