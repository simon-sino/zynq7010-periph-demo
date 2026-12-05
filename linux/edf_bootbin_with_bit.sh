#!/bin/bash
# Copy the framebuffer SDT in and rebuild boot.bin WITH the bitstream.
set -e
EDF="$HOME/edf"
SRC=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt_fb
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$EDF/build"

HWD="$EDF/build/hw_project_sdt"
rm -rf "$HWD"
mkdir -p "$HWD"
cp -r "$SRC"/. "$HWD"/
echo "=== hw description ==="
ls "$HWD"

echo "=== drop sdt-artifacts state ==="
MACHINE=zynqmini bitbake -c cleansstate sdt-artifacts 2>&1 | tail -3 || true

echo "=== bitbake xilinx-bootbin ==="
MACHINE=zynqmini bitbake xilinx-bootbin 2>&1 | tail -12

echo "=== BIF ==="
cat "$EDF"/build/tmp/work/zynqmini-amd-linux-gnueabi/xilinx-bootbin/*/xilinx-bootbin-*/bootgen.bif 2>/dev/null

echo "=== boot.bin ==="
ls -lL "$EDF/build/tmp/deploy/images/zynqmini/boot.bin"
