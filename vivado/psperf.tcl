# psperf.tcl - move the project to the real -3 speed grade and raise the PS clocks.
#
#   * part  -> xc7z010clg400-3   (silicon is -3; the -1 model was pessimistic)
#   * ARM   -> 866.666 MHz       (-3 maximum)
#   * DDR   -> 666.666 MHz       (DDR3-1333, -3 maximum; the ESMT die is a 1866 part)
#
# design_1's PS7 is edited here; build_fb_hdmi.tcl copies that whole CONFIG block
# into design_fb, so one edit covers both block designs.
set proj C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr
open_project $proj
puts "CURRENT_PART: [get_property part [current_project]]"

if {[get_property part [current_project]] ne "xc7z010clg400-3"} {
    set_property part xc7z010clg400-3 [current_project]
    puts "NEW_PART: [get_property part [current_project]]"
    # every IP in the BD is part-specific; regenerate before touching properties
    if {[catch {upgrade_ip [get_ips]} e]} { puts "IP_UPGRADE_WARN: $e" }
} else {
    puts "PART_ALREADY_-3"
}

open_bd_design [get_files design_1.bd]
set ps [get_bd_cells /ps_7_0]
set cfg [list \
    CONFIG.PCW_APU_PERIPHERAL_FREQMHZ {866.666666} \
    CONFIG.PCW_UIPARAM_DDR_FREQ_MHZ   {666.666666} \
]
if {[catch {set_property -dict $cfg $ps} e]} {
    puts "PS_CFG_ERR: $e"
    exit 1
}
puts "PS_CFG_OK"

foreach p {PCW_APU_PERIPHERAL_FREQMHZ PCW_UIPARAM_DDR_FREQ_MHZ \
           PCW_UIPARAM_DDR_PARTNO PCW_UIPARAM_DDR_MEMORY_TYPE \
           PCW_UIPARAM_DDR_BUS_WIDTH PCW_UIPARAM_DDR_CL PCW_UIPARAM_DDR_CWL \
           PCW_UIPARAM_DDR_T_RCD PCW_UIPARAM_DDR_T_RP PCW_UIPARAM_DDR_T_RAS_MIN \
           PCW_UIPARAM_DDR_T_RC PCW_UIPARAM_DDR_T_RFC_MIN PCW_UIPARAM_DDR_T_FAW \
           PCW_UIPARAM_DDR_T_WR PCW_UIPARAM_DDR_BANK_ADDR_COUNT \
           PCW_UIPARAM_DDR_ROW_ADDR_COUNT PCW_UIPARAM_DDR_COL_ADDR_COUNT} {
    if {[catch {set v [get_property CONFIG.$p $ps]} e]} { set v "?" }
    puts "  $p = $v"
}

validate_bd_design
save_bd_design
puts "BD_SAVED"
close_project
puts "DONE"
