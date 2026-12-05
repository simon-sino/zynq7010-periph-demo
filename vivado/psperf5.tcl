# psperf5.tcl - DDR part = "Custom" so the timings match the fitted ESMT die.
#
# Why: every predefined 4 Gb x16 entry makes the IP derive CL=7 / tRCD=7 / tRP=7,
# i.e. 7 x 1.875 ns = 13.125 ns at DDR3-1066, while the ESMT M15T4G16256A-DEB needs
# tAA = tRCD = tRP = 13.91 ns (datasheet page 143) -> 8 clocks are required.
# "Custom" lets ASIC-correct numbers through instead of a 6 % shortfall.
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

try_set $ps PCW_UIPARAM_DDR_PARTNO Custom

# geometry of a 4 Gb x16 device (M15T4G16256A: 16M x 16 x 8 banks)
try_set $ps PCW_UIPARAM_DDR_ROW_ADDR_COUNT 15
try_set $ps PCW_UIPARAM_DDR_COL_ADDR_COUNT 10
try_set $ps PCW_UIPARAM_DDR_BANK_ADDR_COUNT 3
try_set $ps PCW_UIPARAM_DDR_DRAM_WIDTH 16
try_set $ps PCW_UIPARAM_DDR_DEVICE_CAPACITY 4096

# timings in CLOCKS at tCK = 1.875 ns (DDR3-1066)
try_set $ps PCW_UIPARAM_DDR_CL       8
try_set $ps PCW_UIPARAM_DDR_CWL      6
try_set $ps PCW_UIPARAM_DDR_T_RCD    8
try_set $ps PCW_UIPARAM_DDR_T_RP     8
try_set $ps PCW_UIPARAM_DDR_T_RAS_MIN 19
try_set $ps PCW_UIPARAM_DDR_T_RC     26
try_set $ps PCW_UIPARAM_DDR_T_RFC_MIN 139
try_set $ps PCW_UIPARAM_DDR_T_FAW    19
try_set $ps PCW_UIPARAM_DDR_T_WR     8

puts "--- effective ---"
foreach p {PCW_UIPARAM_DDR_PARTNO PCW_UIPARAM_DDR_CL PCW_UIPARAM_DDR_CWL
           PCW_UIPARAM_DDR_T_RCD PCW_UIPARAM_DDR_T_RP PCW_UIPARAM_DDR_T_RAS_MIN
           PCW_UIPARAM_DDR_T_RC PCW_UIPARAM_DDR_T_RFC_MIN PCW_UIPARAM_DDR_T_FAW
           PCW_APU_PERIPHERAL_FREQMHZ PCW_UIPARAM_DDR_FREQ_MHZ} {
    if {[catch {set v [get_property CONFIG.$p $ps]} e]} { set v "?" }
    puts "  $p = $v"
}
save_bd_design
puts "BD_SAVED"
close_project
puts "DONE"
