#!/bin/bash
# Force the device-tree recipe to be rebuilt from the CURRENT SDT and verify.
set -e
EDF="$HOME/edf"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$EDF/build"

W="$EDF/build/tmp/work/zynqmini-amd-linux-gnueabi/device-tree/1.0"
echo "=== what the device-tree recipe currently has ==="
find "$W" -name 'system-top.dts' 2>/dev/null | while read -r f; do
    echo "  $f : reserved-memory=$(grep -c reserved-memory "$f" 2>/dev/null)"
done
find "$W" -name 'zynqmini.dtsi' 2>/dev/null | while read -r f; do
    echo "  $f : simple-framebuffer=$(grep -c simple-framebuffer "$f" 2>/dev/null)"
done

echo "=== cleansstate device-tree ==="
MACHINE=zynqmini bitbake -c cleansstate device-tree 2>&1 | tail -2

echo "=== rebuild device-tree + bootbin ==="
MACHINE=zynqmini bitbake device-tree 2>&1 | tail -4
MACHINE=zynqmini bitbake xilinx-bootbin 2>&1 | tail -4

DTB="$EDF/build/tmp/deploy/images/zynqmini/devicetree/cortexa9-linux.dtb"
echo "=== verify $DTB ==="
ls -lL --time-style=+%H:%M "$DTB"
dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A7 simple-framebuffer | head -12 || echo "  !! still missing"
dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A5 reserved-memory | head -8 || true
