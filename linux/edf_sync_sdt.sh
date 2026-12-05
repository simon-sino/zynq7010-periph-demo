#!/bin/bash
# EDF: swap in a new SDT (new bitstream / PL) and rebuild boot.bin.
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_sync_sdt.sh /mnt/c/.../linux/sdt_fb'
#
# sdt-artifacts is a file:// source of a whole directory, which bitbake does not
# track for changes - so force a rebuild of it and everything downstream.
set -e
EDF="$HOME/edf"
SRC="${1:?usage: edf_sync_sdt.sh <sdt-dir>}"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1 || { tail -20 /tmp/edf_init.log; exit 1; }

# edf-init-build-env normally chdir's into build/, but if it does not (stale
# OE_BUILDDIR from the caller's CWD) bitbake would start a server on /mnt/c,
# where unix sockets are not supported ("sock.bind: Errno 95").
cd "$EDF/build"
unset OE_BUILDDIR
echo "PWD=$(pwd)"

HWD="$EDF/build/hw_project_sdt"
echo "=== replacing $HWD with $SRC ==="
rm -rf "$HWD"
mkdir -p "$HWD"
cp -r "$SRC"/. "$HWD"/
ls "$HWD" | head -12 | sed 's/^/  /'

echo "=== rebuilding device tree + boot.bin ==="
MACHINE=zynqmini bitbake -c cleansstate sdt-artifacts
MACHINE=zynqmini bitbake xilinx-bootbin

echo "=== result ==="
ls -lhL "$EDF/build/tmp/deploy/images/zynqmini/boot.bin" | sed 's/^/  /'
DTB=$(ls -1 "$EDF/build/tmp/deploy/images/zynqmini/devicetree/"*.dtb 2>/dev/null | head -1)
echo "  dtb: $DTB"
if [ -n "$DTB" ]; then
    dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A6 'simple-framebuffer' | head -12
fi
