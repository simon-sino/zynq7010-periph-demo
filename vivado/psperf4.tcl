# psperf4.tcl - pick the fastest DDR part entry the PS7 IP accepts.
#
# The IP's PARTNO list is restricted; for a 4 Gb x16 DDR3L it offers
#   MT41K256M16 RE-15E  (1333)  <- old entry, IP derives CL=7 = 13.1 ns
#   MT41K256M16 RE-125  (1600)  <- this script; closer to the fitted 1866-class die
# and a "Custom" escape hatch.  We want the IP to derive CL >= 8 (>= 15.0 ns) so the
# ESMT M15T4G16256A-DEB's tAA of 13.91 ns is respected.
set proj C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr
open_project $proj
puts "PART: [get_property part [current_project]]"
open_bd_design [get_files design_1.bd]
set ps [get_bd_cells /ps_7_0]

if {[catch {set_property CONFIG.PCW_UIPARAM_DDR_PARTNO {MT41K256M16 RE-125} $ps} e]} {
    puts "PARTNO_FAIL: $e"
} else {
    puts "PARTNO_OK: MT41K256M16 RE-125 (DDR3-1600)"
}
if {[catch {set_property CONFIG.PCW_UIPARAM_DDR_FREQ_MHZ 533.333333 $ps} e]} { puts "FREQ_FAIL: $e" }
if {[catch {set_property CONFIG.PCW_APU_PERIPHERAL_FREQMHZ 866.666666 $ps} e]} { puts "ARM_FAIL: $e" }

puts "--- IP-derived DDR timing ---"
foreach p {PCW_APU_PERIPHERAL_FREQMHZ PCW_UIPARAM_DDR_FREQ_MHZ PCW_UIPARAM_DDR_PARTNO
           PCW_UIPARAM_DDR_CL PCW_UIPARAM_DDR_CWL PCW_UIPARAM_DDR_T_RCD
           PCW_UIPARAM_DDR_T_RP PCW_UIPARAM_DDR_T_RAS_MIN PCW_UIPARAM_DDR_T_RC
           PCW_UIPARAM_DDR_T_FAW PCW_UIPARAM_DDR_T_RFC_MIN} {
    if {[catch {set v [get_property CONFIG.$p $ps]} e]} { set v "?" }
    puts "  $p = $v"
}
save_bd_design
puts "BD_SAVED"
close_project
puts "DONE"
