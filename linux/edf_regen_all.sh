#!/bin/bash
# Regenerate everything that depends on the hardware description, after adding
# the framebuffer to the board overlay:
#   gen-machine-conf  -> conf/dts/<machine>/*.dts   (this is what device-tree.bb compiles!)
#   board overrides   -> console / rootfs / bitstream settings
#   desktop layer     -> x11 packages
#   rebuild device-tree, boot.bin (with .bit) and the disk image
#
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_regen_all.sh'
set -e
EDF="$HOME/edf"
P=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$EDF/build"

echo "=== 1/5 gen-machine-conf (regenerates conf/dts/<machine>/*.dts) ==="
"$EDF/sources/meta-xilinx/meta-xilinx-core/gen-machine-conf/gen-machine-conf" parse-sdt \
    --hw-description hw_project_sdt \
    -c "$EDF/build/sources/meta-zynqmini/conf" \
    --machine-name zynqmini -g full 2>&1 | tail -4

echo "=== 2/5 re-apply board overrides + desktop layer ==="
bash "$P/edf_apply_overrides.sh" 2>&1 | tail -4
bash "$P/edf_apply_desktop.sh"    2>&1 | tail -3

echo "=== 3/5 check the generated DTS now has the framebuffer ==="
grep -c 'simple-framebuffer' "$EDF/build/sources/meta-zynqmini/conf/dts/zynqmini/cortexa9-linux.dts" || true

echo "=== 4/5 rebuild device-tree + boot.bin ==="
MACHINE=zynqmini bitbake -c cleansstate device-tree sdt-artifacts 2>&1 | tail -2
MACHINE=zynqmini bitbake xilinx-bootbin 2>&1 | tail -3

echo "=== 5/5 rebuild disk image ==="
MACHINE=zynqmini bitbake edf-linux-disk-image 2>&1 | tail -5

echo "=== verify deployed dtb ==="
DTB="$EDF/build/tmp/deploy/images/zynqmini/devicetree/cortexa9-linux.dtb"
ls -lL --time-style=+%H:%M "$DTB"
dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A7 simple-framebuffer | head -10 || echo "  !! STILL MISSING"
echo "=== images ==="
ls -lhL "$EDF"/build/tmp/deploy/images/zynqmini/*.wic.xz "$EDF"/build/tmp/deploy/images/zynqmini/boot.bin
