#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
UB=$(ls -1t "$D"/u-boot-zynqmini-*.dtb 2>/dev/null | head -1)
echo "=== u-boot control FDT: $UB ==="
ls -lL --time-style=+%H:%M "$UB"
echo "--- /chosen ---"
dtc -I dtb -O dts "$UB" 2>/dev/null | grep -A12 'chosen {' | head -18
echo "--- simple-framebuffer? ---"
dtc -I dtb -O dts "$UB" 2>/dev/null | grep -A7 simple-framebuffer | head -10 || echo "  !! MISSING in u-boot FDT"
echo "--- reserved-memory? ---"
dtc -I dtb -O dts "$UB" 2>/dev/null | grep -c reserved-memory
echo "--- usb/ethernet markers ---"
dtc -I dtb -O dts "$UB" 2>/dev/null | grep -cE 'usb-nop-xceiv|rgmii-id|broken-cd'
