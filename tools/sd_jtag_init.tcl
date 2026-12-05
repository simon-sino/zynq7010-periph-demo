# sd_jtag_init.tcl - drive the Zynq SDHCI (SD0) through a raw SD init sequence
# from JTAG.  No app, no UART: results come straight back to the console, so
# the SD card path can be validated independently of firmware.
#
# Wiring on zynq_mini (U5 = xc7z010clg400):
#   MIO40 SCK, 41 CMD, 42..45 D0..D3  (bank1, 1.8 V)
#     -> U21 TXS02612 level shifter, SEL (pin24) strapped low by R53 4k7
#     -> port B0 -> CARD1 TF-01A socket (3.3 V, always powered)
#   No card-detect, no write-protect wired to the PS.
#
# usage: xsdb sd_jtag_init.tcl
connect
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}

set SD 0xE0100000
proc rw {o} { set s [lindex [mrd -force [expr {$::SD + $o}]] 1]; scan $s %x v; return $v }
proc ww {o v} { mwr -force -size w [expr {$::SD + $o}] [expr {$v & 0xFFFFFFFF}] }
proc rh {o} { return [expr {[rw [expr {$o & 0xFFFFFFFC}]] >> (8 * ($o & 3)) & 0xFFFF}] }
proc wh {o v} { mwr -force -size h [expr {$::SD + $o}] [expr {$v & 0xFFFF}] }
proc rb {o} { return [expr {([rw [expr {$o & 0xFFFFFFFC}]] >> (8 * ($o & 3))) & 0xFF}] }
proc wb {o v} { mwr -force -size b [expr {$::SD + $o}] [expr {$v & 0xFF}] }

puts [format "HOST_VER=%04X CAPS=%08X PRES=%08X" [rh 0xFE] [rw 0x40] [rw 0x24]]

# --- 1. soft reset, power 3.3 V, 390 kHz clock -------------------------------
wb 0x2F 1
for {set i 0} {$i < 2000} {incr i} { if {[rb 0x2F] == 0} break }
puts "RESET_OK=[expr {$i < 2000}]"
wb 0x2E 0x0E
wb 0x29 0x0F
wh 0x2C 0x8001
for {set i 0} {$i < 2000} {incr i} { if {[rh 0x2C] & 0x2} break }
puts "CLK_STABLE=[expr {$i < 2000}] CLK=[format 0x%04X [rh 0x2C]]"
wh 0x2C 0x8005
after 5

proc sdc {idx arg resp chk} {
    wh 0x30 0xFFFF
    wh 0x32 0xFFFF
    ww 0x08 $arg
    set f $resp
    if {$chk} { set f [expr {$f | 0x08 | 0x10}] }
    wh 0x0E [expr {($idx << 8) | $f}]
    for {set i 0} {$i < 3000} {incr i} {
        set e [rh 0x32]
        if {$e != 0} { return [list "ERR" $e 0 0 0 0] }
        if {[rh 0x30] & 0x1} { wh 0x30 0x1 ; return [list OK [rw 0x10] [rw 0x14] [rw 0x18] [rw 0x1C] 0] }
    }
    return [list TIMEOUT [rh 0x32] 0 0 0 0]
}
proc pp {tag res} { puts [format "%-26s %s" $tag [join $res " "]] }

pp "CMD0  GO_IDLE_STATE"   [sdc 0  0x00000000 0x00 0]
after 2
set r8 [sdc 8 0x000001AA 0x02 1]
pp "CMD8  SEND_IF_COND" $r8
if {[lindex $r8 0] ne "OK"} {
    puts "NO_CARD: CMD8 unanswered -> slot empty (insert a microSD and rerun)"
    exit
}
puts [format "CMD8 echo: %08X (want ???1AA)" [lindex $r8 1]]

set ocr 0
for {set k 0} {$k < 60} {incr k} {
    set r55 [sdc 55 0 0x02 1]
    if {[lindex $r55 0] ne "OK"} { pp "CMD55" $r55 ; break }
    set r41 [sdc 41 0x40FF8000 0x02 0]
    if {[lindex $r41 0] ne "OK"} { pp "ACMD41" $r41 ; break }
    set ocr [lindex $r41 1]
    if {$ocr & 0x80000000} { break }
    after 5
}
puts [format "ACMD41 OCR=%08X ready=%d hcs=%d" $ocr [expr {($ocr>>31)&1}] [expr {($ocr>>30)&1]}]

pp "CMD2  ALL_SEND_CID"    [sdc 2 0x00000000 0x01 1]
set r3 [sdc 3 0x00000000 0x02 1]
pp "CMD3  SEND_RELATIVE_ADDR" $r3
set rca [expr {([lindex $r3 1] >> 16) & 0xFFFF}]
puts [format "RCA=0x%04X" $rca]
pp "CMD9  SEND_CSD"        [sdc 9 [expr {$rca << 16}] 0x01 1]
pp "CMD7  SELECT_CARD"     [sdc 7 [expr {$rca << 16}] 0x03 1]
puts [format "FINAL PRES=%08X card_in=%d" [rw 0x24] [expr {([rw 0x24]>>16)&1}]]
