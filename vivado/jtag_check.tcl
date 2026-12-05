# jtag_check.tcl - JTAG chain detection + optional bitstream programming
# usage: vivado -mode batch -source jtag_check.tcl -nojournal -nolog -tclargs [bitfile]
set bitfile ""
if {$argc >= 1} { set bitfile [lindex $argv 0] }
puts "ARGS: bitfile=$bitfile"

if {[catch {open_hw_manager} err]} {
    puts "OPEN_HW_FAIL: $err"
} else {
    if {[catch {connect_hw_server -url localhost:3121} err]} {
        puts "CONNECT_FAIL: $err"
    } else {
        puts "CONNECT_OK localhost:3121"
        set tgts [get_hw_targets]
        puts "TARGETS: $tgts"
        if {[llength $tgts] == 0} {
            puts "NO_JTAG_TARGET: no JTAG cable/target detected - check USB cable and board power"
        } else {
            open_hw_target [lindex $tgts 0]
            puts "TARGET_REPORT: [report_hw_target]"
            set devs [get_hw_devices]
            puts "DEVICES: $devs"
            catch {puts [report_hw_devices]}
            foreach d $devs {
                set nm "?"
                set idc "?"
                set part "?"
                set prog "?"
                catch {set nm [get_property NAME $d]}
                catch {set idc [format "0x%08X" [get_property JTAG_IDCODE $d]]}
                catch {set part [get_property PART $d]}
                catch {set prog [get_property IS_PROGRAMMED $d]}
                puts "  DEV: name=$nm part=$part idcode=$idc programmed=$prog"
            }
            if {$bitfile ne "" && [llength $devs] > 0} {
                set d ""
                foreach d2 $devs {
                    set p2 ""
                    catch {set p2 [get_property PART $d2]}
                    if {[string match "*xc7*" $p2] || [string match "*zynq*" $p2] || [string match "*versal*" $p2]} {
                        set d $d2
                    }
                }
                if {$d eq ""} { set d [lindex $devs end] }
                puts "PROGRAM_DEV: $d"
                catch {current_hw_device $d}
                catch {refresh_hw_device $d}
                set_property PROGRAM.FILE $bitfile $d
                if {[catch {program_hw_devices $d} err]} {
                    puts "PROGRAM_FAIL: $err"
                } else {
                    puts "PROGRAM_OK: programmed $d with $bitfile"
                    catch {puts "  programmed_now=[get_property IS_PROGRAMMED $d]"}
                }
            }
            close_hw_target
        }
        catch {disconnect_hw_server}
    }
    catch {close_hw_manager}
}
puts "JTAG_CHECK_DONE"
