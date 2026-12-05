# psperf2.tcl - -3 silicon, ARM at the -3 maximum, DDR left at the 7Z010 PHY ceiling.
#
# Facts behind this shape:
#   * part is now xc7z010clg400-3 (silicon confirmed by the package marking)
#   * 7Z010's PS DDR3 PHY tops out at DDR3-1066 / 533.33 MHz for every speed grade,
#     so 666.666 is refused by the IP ("out of range {200, 534}") - not a config bug
#   * ARM on -3 goes to 866.666 MHz
#   * CL is pinned to 8 (15 ns) because the fitted ESMT M15T4G16256A-DEB needs
#     tAA >= 13.91 ns; CL=7 would be 13.1 ns and violates the DRAM
set proj C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr
open_project $proj
puts "PART: [get_property part [current_project]]"
open_bd_design [get_files design_1.bd]
set ps [get_bd_cells /ps_7_0]

proc try_set {ps prop val} {
    if {[catch {set_property CONFIG.$prop $val $ps} e]} {
        puts "  SET_FAIL $prop = $val"
    } else {
        puts "  SET_OK   $prop = $val"
    }
}

try_set $ps PCW_APU_PERIPHERAL_FREQMHZ 866.666666
try_set $ps PCW_UIPARAM_DDR_FREQ_MHZ   533.333333
try_set $ps PCW_UIPARAM_DDR_CL         8
try_set $ps PCW_UIPARAM_DDR_CWL        6
try_set $ps PCW_UIPARAM_DDR_T_RCD      8
try_set $ps PCW_UIPARAM_DDR_T_RP       8
try_set $ps PCW_UIPARAM_DDR_T_RAS_MIN  19
try_set $ps PCW_UIPARAM_DDR_T_RC       26
try_set $ps PCW_UIPARAM_DDR_T_RFC_MIN  139
try_set $ps PCW_UIPARAM_DDR_T_FAW      19
try_set $ps PCW_UIPARAM_DDR_T_WR       8

puts "--- effective values ---"
foreach p {PCW_APU_PERIPHERAL_FREQMHZ PCW_UIPARAM_DDR_FREQ_MHZ PCW_UIPARAM_DDR_PARTNO
           PCW_UIPARAM_DDR_CL PCW_UIPARAM_DDR_CWL PCW_UIPARAM_DDR_T_RCD
           PCW_UIPARAM_DDR_T_RP PCW_UIPARAM_DDR_T_RAS_MIN PCW_UIPARAM_DDR_T_RC
           PCW_UIPARAM_DDR_T_RFC_MIN PCW_UIPARAM_DDR_T_FAW} {
    if {[catch {set v [get_property CONFIG.$p $ps]} e]} { set v "?" }
    puts "  $p = $v"
}

validate_bd_design
save_bd_design
puts "BD_SAVED"
close_project
puts "DONE"
