#!/bin/bash
# EDF step 3: build boot.bin (FSBL + bitstream + u-boot + board dtb) for zynqmini.
# Run as builder:  wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_bootbin.sh'
#
# edf-init-build-env chdir's into $HOME/edf/build -> use absolute paths only.
set -e
EDF="$HOME/edf"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1 || { tail -20 /tmp/edf_init.log; exit 1; }

MACHINE=zynqmini bitbake xilinx-bootbin

echo "== deployed =="
ls -lh "$EDF/build/tmp/deploy/images/zynqmini/" | sed 's/^/  /'
