#!/bin/bash
# Rebuild only what depends on the DT: device-tree -> boot.bin -> disk image.
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_rebuild_dtbimg.sh'
set -e
EDF="$HOME/edf"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$EDF/build"

echo "=== bbappend visible? ==="
MACHINE=zynqmini bitbake-layers show-appends 2>/dev/null | grep -A2 'device-tree.bb' | head -4 || true

echo "=== rebuild device-tree ==="
MACHINE=zynqmini bitbake -c cleansstate device-tree 2>&1 | tail -2
MACHINE=zynqmini bitbake device-tree 2>&1 | tail -3

DTB="$EDF/build/tmp/deploy/images/zynqmini/devicetree/cortexa9-linux.dtb"
echo "=== dtb check ==="
ls -lL --time-style=+%H:%M "$DTB"
dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A7 simple-framebuffer | head -10 || echo "  !! MISSING"

echo "=== boot.bin + image ==="
MACHINE=zynqmini bitbake xilinx-bootbin 2>&1 | tail -2
MACHINE=zynqmini bitbake edf-linux-disk-image 2>&1 | tail -3
ls -lhL "$EDF"/build/tmp/deploy/images/zynqmini/boot.bin "$EDF"/build/tmp/deploy/images/zynqmini/*.wic.xz
