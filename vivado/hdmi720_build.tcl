# hdmi720_build.tcl - BD already swapped by swap_hdmi720.tcl; this only fixes
# the stale XDC clock references and rebuilds synth/impl/bitstream.

set proj C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr
open_project $proj

# ---- board.xdc was rebuilt from scratch (the old one was truncated); nothing
# to strip here any more.  Just make sure the stale Verilog clocks are gone.
set xdcfile C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/constraints/board.xdc
set fh [open $xdcfile r]
set txt [read $fh]
close $fh
if {[string first "get_clocks clk_px" $txt] >= 0} { puts "XDC_STILL_HAS_OLD_CLOCKS" } else { puts "XDC_CLEAN" }

# Linux framebuffer design keeps its own XDC; disable it for this build and make
# sure board.xdc is actually enabled (the Linux build had left it disabled, which
# is why a whole run produced an unconstrained bitstream attempt).
foreach x {fb_hdmi.xdc} {
    set fx [get_files -quiet *$x]
    if {$fx ne ""} { set_property is_enabled false $fx }
}
set bdx [get_files -quiet *constraints/board.xdc]
set_property is_enabled true $bdx
set_property used_in_synthesis true $bdx
set_property used_in_implementation true $bdx
puts "BOARD_XDC_ENABLED [get_property is_enabled $bdx]"

set wf [get_files -quiet *design_1_wrapper.v]
if {$wf ne ""} { remove_files -quiet $wf; file delete -force $wf }
make_wrapper -files [get_files design_1.bd] -top -import
set_property top design_1_wrapper [current_fileset]
puts "WRAPPER_OK"

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
puts "SYNTH_PROGRESS=[get_property PROGRESS [get_runs synth_1]]"

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL_PROGRESS=[get_property PROGRESS [get_runs impl_1]]"
puts "TIMING: WNS=[get_property STATS.WNS [get_runs impl_1]] WHS=[get_property STATS.WHS [get_runs impl_1]]"

set bit [get_property DIRECTORY [get_runs impl_1]]/design_1_wrapper.bit
if {[file exists $bit]} { puts "BITSTREAM: $bit [file size $bit]" } else { puts "BITSTREAM_MISSING" }
puts "ALL_DONE"
