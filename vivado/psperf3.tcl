# psperf3.tcl - final PS setting for the -3 part.
#
# Key correction: the DDR part entry drives every timing the IP computes.  The old
# entry MT41K256M16RE-15E is a 1333 part, so at 533 MHz Vivado picked CL=7 (13.1 ns)
# which is BELOW the fitted ESMT M15T4G16256A-DEB's tAA of 13.91 ns.  The right entry
# is the 1866 bin of the same 4 Gb x16 device (MT41K256M16TW-107, 1071 ps), which is
# the same speed class as the ESMT die; the IP then derives CL=8 (15.0 ns) - matching
# the datasheet numbers computed in PS_PERF_PLAN.md.
#
# DDR frequency stays 533.333 MHz: the 7Z010 PS DDR3 PHY tops out at DDR3-1066 for
# every speed grade (the IP refuses anything above 534 MHz).
set proj C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr
open_project $proj
puts "PART: [get_property part [current_project]]"
open_bd_design [get_files design_1.bd]
set ps [get_bd_cells /ps_7_0]

if {[catch {unlock_bd_design [current_bd_design]} e]} { puts "unlock: skipped ($e)" }

proc try_set {ps prop val} {
    if {[catch {set_property CONFIG.$prop $val $ps} e]} {
        puts "  SET_FAIL $prop = $val"
    } else {
        puts "  SET_OK   $prop = $val"
    }
}

try_set $ps PCW_UIPARAM_DDR_PARTNO  MT41K256M16TW-107
try_set $ps PCW_APU_PERIPHERAL_FREQMHZ 866.666666
try_set $ps PCW_UIPARAM_DDR_FREQ_MHZ   533.333333

puts "--- effective values (IP-computed) ---"
foreach p {PCW_APU_PERIPHERAL_FREQMHZ PCW_UIPARAM_DDR_FREQ_MHZ PCW_UIPARAM_DDR_PARTNO
           PCW_UIPARAM_DDR_MEMORY_TYPE PCW_UIPARAM_DDR_BUS_WIDTH
           PCW_UIPARAM_DDR_CL PCW_UIPARAM_DDR_CWL PCW_UIPARAM_DDR_T_RCD
           PCW_UIPARAM_DDR_T_RP PCW_UIPARAM_DDR_T_RAS_MIN PCW_UIPARAM_DDR_T_RC
           PCW_UIPARAM_DDR_T_RFC_MIN PCW_UIPARAM_DDR_T_FAW PCW_UIPARAM_DDR_T_WR} {
    if {[catch {set v [get_property CONFIG.$p $ps]} e]} { set v "?" }
    puts "  $p = $v"
}

if {[catch {validate_bd_design} e]} { puts "VALIDATE_WARN: $e" }
save_bd_design
puts "BD_SAVED"
close_project
puts "DONE"
