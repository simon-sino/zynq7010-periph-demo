# catch_exc.tcl - install a minimal exception catcher in OCM, run the app,
# then report the faulting address.  The app's linker script puts its vector
# table at 0x100000 (DDR) while the A9 vectors to 0x0, so a crash currently
# slides through empty OCM and reports nothing.
#
# stub at 0x000: 8 x "b 0x100"
# stub at 0x100:  ldr r0,[pc,#8] ; str lr,[r0] ; b .    (r0 = 0x2000)
connect
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}
rst -processor
after 200
source "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_app/_ide/psinit/ps7_init.tcl"
ps7_init
ps7_post_config
puts "PS7_READY"

# b <0x100> from each vector slot
foreach a {0x00 0x04 0x08 0x0C 0x10 0x14 0x18 0x1C} {
    set off [expr {(0x100 - ($a + 8)) / 4}]
    set ins [expr {0xEA000000 | ($off & 0xFFFFFF)}]
    mwr -force -size w $a $ins
}
mwr -force -size w 0x100 0xE59F0008
mwr -force -size w 0x104 0xE580E000
mwr -force -size w 0x108 0xEAFFFFFE
mwr -force -size w 0x10C 0xE1A00000
mwr -force -size w 0x110 0x00002000
mwr -force -size w 0x2000 0xDEADBEEF
puts "STUB_INSTALLED"

dow "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_app/src/build/demo_app.elf"
puts "DOWNLOAD_DONE"
after 200
con
after 6000
catch {stop}

proc rw {a} { set s [lindex [mrd -force $a] 1]; scan $s %x v; return $v }
puts "FAULT_LR=[format 0x%08X [rw 0x2000]]"
puts "PC=[rrd pc] CPSR=[rrd cpsr]"
puts "GBOOT=[rw 0x00118314]"
