#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
UB=$(ls -1t "$D"/u-boot-zynqmini-*.dtb | head -1)
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)

echo "=== u-boot control FDT ==="
ls -lL --time-style=+%H:%M "$UB" | awk '{print "  "$5" bytes  "$6" "$7}'
echo "--- /chosen bootargs ---"
dtc -I dtb -O dts "$UB" 2>/dev/null | grep -A3 'chosen {' | head -8
echo "--- both markers ---"
printf "  simple-framebuffer: %s\n" "$(dtc -I dtb -O dts "$UB" 2>/dev/null | grep -c simple-framebuffer)"
printf "  console=ttyPS1    : %s\n" "$(dtc -I dtb -O dts "$UB" 2>/dev/null | grep -c 'ttyPS1')"

echo "=== new wic partition table ==="
fdisk -l "$WIC" 2>/dev/null | tail -4

echo "=== partition 1 contents ==="
START=$(fdisk -l "$WIC" 2>/dev/null | awk '$1 ~ /\.wic1$/ {print $2; exit}')
echo "  partition 1 starts at sector $START -> offset $((START*512))"
mdir -i "$WIC"@@$((START*512)) ::/ 2>&1 | head -14

echo "=== final artifacts in Windows ==="
ls -lh /mnt/c/Users/Simon/Documents/Zynq/boot-fb-desktop.bin /mnt/c/Users/Simon/Documents/Zynq/edf-linux-disk-image-desktop.wic.xz | awk '{print "  "$5"  "$NF}'
