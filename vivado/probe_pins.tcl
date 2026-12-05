# probe_pins.tcl - dump Vivado package pin database for xc7z010 clg400
set proj "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr"
catch {open_project $proj} err
catch {open_run synth_1} err2
puts "project open: [get_property NAME [current_project]]"

set all [get_package_pins]
puts "total package pins: [llength $all]"

set f [open "pinout_dump.txt" w]
foreach pp $all {
    set name  [get_property NAME $pp]
    set func  [get_property PIN_FUNC $pp]
    set bank  [get_property BANK $pp]
    set nfunc [get_property PIN_FUNC_COUNT $pp]
    set cls   [get_property CLASS $pp]
    puts $f "$name,$bank,$func,$nfunc,$cls"
}
close $f
puts "wrote pinout_dump.txt"

# focus on the 34 H2 EMIO GPIO balls
set emio {W14 Y14 T16 U17 V15 W15 U14 U15 U18 U19 N18 P19 N20 P20 T20 U20 V20 W20 Y18 Y19 V16 W16 R16 R17 T17 R18 V17 V18 W18 W19 N17 P18 P15 P16}
puts "=== EMIO / H2 balls ==="
foreach b $emio {
    set pp [get_package_pins -quiet -filter "NAME==$b"]
    if {$pp eq ""} { puts "$b : NOT-FOUND"; continue }
    puts "$b bank=[get_property BANK $pp] func=[get_property PIN_FUNC $pp] restrictions=[get_property PIN_RESTRICTIONS $pp]"
}
puts "=== done ==="
exit 0
