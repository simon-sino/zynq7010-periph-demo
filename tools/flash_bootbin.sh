#!/bin/bash
# Install BOOT.bin into the on-board QSPI flash (W25Q256FV) without Vivado's
# hw_cfgmem helper bitstreams (which this install does not ship):
#   - load flash_writer.elf (PS-only: UART1 + QSPI)
#   - push BOOT.bin into DDR at 0x08000000 over JTAG
#   - hand over via the control block at 0x07FFF000 and poll status
#
#   tools/flash_bootbin.sh            # flash ./BOOT.bin
#   tools/flash_bootbin.sh <file>     # flash an arbitrary image
set -e

PROJ="/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo"
XSDB="/c/AMDDesignTools/2026.1/Vitis/bin/xsdb.bat"
ELF="$PROJ/vitis/flash_writer/build/flash_writer.elf"
IMG="${1:-$PROJ/BOOT.bin}"
TCL="/c/Users/Simon/AppData/Local/hermes/cache/scratch/flash_bootbin.tcl"
SRC=0x08000000

[ -f "$ELF" ] || { echo "missing $ELF (run vitis/flash_writer/build_flash_writer.sh)"; exit 1; }
[ -f "$IMG" ] || { echo "missing $IMG (run tools/make_bootbin.sh)"; exit 1; }
SIZE=$(stat -c %s "$IMG")
PROJ_WIN=$(cygpath -m "$PROJ")

echo "image: $IMG ($SIZE bytes)"

cat > "$TCL" <<EOF
connect
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}
rst -processor
after 300
source "$PROJ_WIN/vitis/demo_platform/export/demo_platform/hw/sdt/ps7_init.tcl"
ps7_init
ps7_post_config
puts "PS_INIT_DONE"
dow "$(cygpath -m "$ELF")"
puts "WRITER_LOADED"
dow -data "$(cygpath -m "$IMG")" $SRC
puts "IMAGE_LOADED"
mwr -force -size w 0x07FFF004 $SRC
mwr -force -size w 0x07FFF008 $SIZE
mwr -force -size w 0x07FFF010 0
mwr -force -size w 0x07FFF014 0
mwr -force -size w 0x07FFF000 0x464C5348
puts "GO"
con
set done 0
for {set i 0} {\$i < 400} {incr i} {
    after 1000
    set s [lindex [mrd -force 0x07FFF010] 1]
    scan \$s %x st
    set p [lindex [mrd -force 0x07FFF014] 1]
    scan \$p %x prog
    if {\$i % 5 == 0} { puts "  status=\$st progress=\$prog" }
    if {\$st == 2} { puts "FLASH_STATUS=OK"; set done 1; break }
    if {\$st == 3} { puts "FLASH_STATUS=ERROR"; set done 1; break }
}
if {\$done == 0} { puts "FLASH_STATUS=TIMEOUT" }
catch {stop}
EOF

timeout 600 "$XSDB" "$(cygpath -m "$TCL")" 2>&1 | grep -E "PS_INIT_DONE|WRITER_LOADED|IMAGE_LOADED|GO|status=|FLASH_STATUS|ERROR"
