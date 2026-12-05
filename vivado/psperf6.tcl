# psperf6.tcl - DDR timings at the JEDEC DDR3-1066 bin, as the die is rated 1866.
#
# The datasheet's -1866 "Supported CL" table (page 143) lists CL7/CWL6 for
# 1.875 <= tCK < 2.5, and note 6 on page 145 says an 1866 bin part "also supports
# functional operation at lower frequencies as shown in the table ... verified by
# Design/Characterization".  So at DDR3-1066 the part is specified at the 1066 bin
# values, not the 1866 bin's absolute ns: CL = tRCD = tRP = 7 clocks (13.125 ns).
#
# tRAS/tRC/tFAW stay at the die-level minimums (tighter than the 1066 bin):
#   tRAS 34 ns -> 19 clocks (35.6 ns)   (1066 bin would be 36 ns -> 20)
#   tRC        -> 26 clocks (48.75 ns)  (1066 bin would be 49.1 ns -> 27)
#   tFAW 35 ns -> 19 clocks (35.6 ns)   (1066 bin would be 50 ns -> 27)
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

# 1066 bin
try_set $ps PCW_UIPARAM_DDR_CL       7
try_set $ps PCW_UIPARAM_DDR_CWL      6
try_set $ps PCW_UIPARAM_DDR_T_RCD    7
try_set $ps PCW_UIPARAM_DDR_T_RP     7
# die-level minimums (tighter than the 1066 bin)
try_set $ps PCW_UIPARAM_DDR_T_RAS_MIN 19
try_set $ps PCW_UIPARAM_DDR_T_RC     26
try_set $ps PCW_UIPARAM_DDR_T_FAW    19
try_set $ps PCW_UIPARAM_DDR_T_WR     8
try_set $ps PCW_UIPARAM_DDR_T_RFC_MIN 139

puts "--- effective ---"
foreach p {PCW_APU_PERIPHERAL_FREQMHZ PCW_UIPARAM_DDR_FREQ_MHZ PCW_UIPARAM_DDR_PARTNO
           PCW_UIPARAM_DDR_CL PCW_UIPARAM_DDR_CWL PCW_UIPARAM_DDR_T_RCD
           PCW_UIPARAM_DDR_T_RP PCW_UIPARAM_DDR_T_RAS_MIN PCW_UIPARAM_DDR_T_RC
           PCW_UIPARAM_DDR_T_FAW PCW_UIPARAM_DDR_T_WR} {
    if {[catch {set v [get_property CONFIG.$p $ps]} e]} { set v "?" }
    puts "  $p = $v"
}
save_bd_design
puts "BD_SAVED"
close_project
puts "DONE"
