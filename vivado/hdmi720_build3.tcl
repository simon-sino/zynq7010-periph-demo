# hdmi720_build3.tcl - full rebuild that also refreshes the block-design module
# reference's OUT-OF-CONTEXT synthesis run.
#
# design_1_hdmi720_0_0_synth_1 is a separate OOC run: editing the VHDL and
# resetting only synth_1 leaves the OOC netlist stale, so the bitstream gets
# built from the previous version of hdmi720_top (that is why two runs produced
# byte-identical failing paths).  Reset it explicitly before synth_1.

open_project C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr

foreach x [get_files -quiet *fb_hdmi.xdc] { set_property is_enabled false $x }
set bdx [get_files -quiet *constraints/board.xdc]
set_property is_enabled true $bdx
set_property used_in_synthesis true $bdx
set_property used_in_implementation true $bdx
puts "BOARD_XDC_ENABLED"

set wf [get_files -quiet *design_1_wrapper.v]
if {$wf ne ""} { remove_files -quiet $wf; file delete -force $wf }
make_wrapper -files [get_files design_1.bd] -top -import
set_property top design_1_wrapper [current_fileset]

# --- refresh the module-ref OOC run first
foreach r [get_runs -quiet] {
    if {[string match *hdmi720* $r]} {
        puts "OOC_RUN: $r"
        reset_run $r
        launch_runs $r -jobs 8
        wait_on_run $r
        puts "OOC_PROGRESS=[get_property PROGRESS $r]"
    }
}

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
puts "SYNTH_PROGRESS=[get_property PROGRESS [get_runs synth_1]]"

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL_PROGRESS=[get_property PROGRESS [get_runs impl_1]]"
puts "TIMING: WNS=[get_property STATS.WNS [get_runs impl_1]] WHS=[get_property STATS.WHS [get_runs impl_1]]"

set bit [get_property DIRECTORY [get_runs impl_1]]/design_1_wrapper.bit
if {[file exists $bit]} { puts "BITSTREAM: $bit [file size $bit]" } else { puts "BITSTREAM_MISSING" }
puts "ALL_DONE"
