# swap_hdmi720.tcl - replace the broken hdmi_tx_top (1024x768, never worked on
# this board) with the verified 720p HDMI core, keeping the block design's
# wiring, the AXI GPIO pattern control and board.xdc untouched.
#
#   1. add the VHDL sources (hdmi720/*.vhd)
#   2. in design_1: create module ref hdmi720_top as /hdmi720_0, move every net
#      of /hdmi_tx_top_0 onto the matching pin, delete the old cell
#   3. drop the two constraints in board.xdc that referenced the old MMCM
#      clock names (clk_px / clk_5x)
#   4. rebuild synth + impl + bitstream

set proj C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr
set rtl  C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/srcs/hdl/hdmi720

open_project $proj

# ---------------------------------------------------------------- 1. sources
foreach f [glob $rtl/*.vhd] { add_files -norecurse -fileset sources_1 $f }

# the Linux framebuffer design's XDC constrains different port names; keep it
# disabled while we build design_1
foreach x {fb_hdmi.xdc} {
    set fx [get_files -quiet *$x]
    if {$fx ne ""} { set_property is_enabled false $fx; puts "XDC_DISABLED $x" }
}

# ---------------------------------------------------------------- 2. BD
open_bd_design [get_files design_1.bd]

if {[llength [get_bd_cells -quiet /hdmi720_0]] > 0} {
    delete_bd_objs [get_bd_cells /hdmi720_0]
}

# Remove the old cell first: its output pins currently drive the TMDS/hdmi_5v_en
# ports, and connecting the new outputs to the same ports while the old cell
# still exists would be a multi-driver conflict.
if {[llength [get_bd_cells -quiet /hdmi_tx_top_0]] > 0} {
    delete_bd_objs [get_bd_cells /hdmi_tx_top_0]
    puts "OLD_CELL_DELETED"
}

set np [create_bd_cell -type module -reference hdmi720_top hdmi720_0]

# Connect explicitly to the SOURCE objects (port / upstream pin).  Handing
# connect_bd_net a net object obtained from get_bd_nets is rejected by the BD
# engine (BD 41-701) for these port nets.
connect_bd_net [get_bd_ports /clk_50m]                [get_bd_pins /hdmi720_0/clk_50m]
connect_bd_net [get_bd_pins /ps_7_0/FCLK_RESET0_N]    [get_bd_pins /hdmi720_0/rst_n]
connect_bd_net [get_bd_pins /axi_gpio_1/gpio_io_o]    [get_bd_pins /hdmi720_0/pattern]
connect_bd_net [get_bd_ports /tmds_clk_p]             [get_bd_pins /hdmi720_0/tmds_clk_p]
connect_bd_net [get_bd_ports /tmds_clk_n]             [get_bd_pins /hdmi720_0/tmds_clk_n]
connect_bd_net [get_bd_ports /tmds_d0_p]              [get_bd_pins /hdmi720_0/tmds_d0_p]
connect_bd_net [get_bd_ports /tmds_d0_n]              [get_bd_pins /hdmi720_0/tmds_d0_n]
connect_bd_net [get_bd_ports /tmds_d1_p]              [get_bd_pins /hdmi720_0/tmds_d1_p]
connect_bd_net [get_bd_ports /tmds_d1_n]              [get_bd_pins /hdmi720_0/tmds_d1_n]
connect_bd_net [get_bd_ports /tmds_d2_p]              [get_bd_pins /hdmi720_0/tmds_d2_p]
connect_bd_net [get_bd_ports /tmds_d2_n]              [get_bd_pins /hdmi720_0/tmds_d2_n]
connect_bd_net [get_bd_ports /hdmi_5v_en]             [get_bd_pins /hdmi720_0/hdmi_5v_en]
puts "REWIRED_ALL"

regenerate_bd_layout
validate_bd_design
save_bd_design
puts "BD_SAVED"

# ---------------------------------------------------------------- 3. stale XDC lines
set xdc [get_files C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/constraints/board.xdc]
set fh [open $xdc r]
set txt [read $fh]
close $fh
set out {}
foreach line [split $txt "\n"] {
    if {[string match "*get_clocks clk_px*"] || [string match "*get_clocks clk_5x*"]} {
        puts "XDC_DROP: $line"
        continue
    }
    lappend out $line
}
set fh [open $xdc w]
puts -nonewline $fh [join $out "\n"]
close $fh

# ---------------------------------------------------------------- 4. rebuild
set wf [get_files -quiet *design_1_wrapper.v]
if {$wf ne ""} { remove_files -quiet $wf; file delete -force $wf }
make_wrapper -files [get_files design_1.bd] -top -import
set_property top design_1_wrapper [current_fileset]

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { puts "SYNTH_FAIL"; exit 1 }
puts "SYNTH_OK"

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { puts "IMPL_FAIL"; exit 1 }
puts "IMPL_OK"

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
puts "TIMING: WNS=$wns WHS=$whs"

set bit [get_property DIRECTORY [get_runs impl_1]]/design_1_wrapper.bit
puts "BITSTREAM: $bit [file size $bit]"
puts "ALL_OK"
