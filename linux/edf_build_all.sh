#!/bin/bash
# EDF step 3+4: build boot.bin and the disk image (desktop variant).
# Run as builder:  wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_build_all.sh'
#
# Requires (run once, in this order):
#   edf_sdtgen (Windows Vitis sdtgen.bat)  -> linux/sdt
#   edf_machineconf2.sh                    -> machine conf
#   edf_apply_overrides.sh                 -> console/rootfs overrides
#   edf_apply_desktop.sh                   -> x11 + simplefb + mini-desktop
set -e
EDF="$HOME/edf"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1 || { tail -20 /tmp/edf_init.log; exit 1; }

echo "=== boot.bin (FSBL + bitstream + u-boot + dtb) ==="
MACHINE=zynqmini bitbake xilinx-bootbin

echo "=== disk image (esp + storage + ext4 rootfs, desktop) ==="
MACHINE=zynqmini bitbake edf-linux-disk-image

echo "=== deployed ==="
ls -lh "$EDF/build/tmp/deploy/images/zynqmini/" | sed 's/^/  /'
