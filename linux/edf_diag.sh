#!/bin/bash
# Diagnose / repair the bitbake server state for the EDF build dir.
set -x
pkill -9 -f bitbake 2>/dev/null
sleep 2
rm -f "$HOME/edf/build/bitbake.lock" "$HOME/edf/build/bitbake.sock" "$HOME/edf/build/bitbake-cookerdaemon.log"
SRC=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt_fb
rm -rf "$SRC/conf" "$SRC/extracted" "$SRC/bitbake.lock" "$SRC/bitbake.sock" "$SRC/bitbake-cookerdaemon.log"
set +x

echo "=== bitbake processes ==="
pgrep -af bitbake | head -3 || echo "none"
echo "=== SDT dir content ==="
ls "$SRC"

cd "$HOME/edf"
source "$HOME/edf/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$HOME/edf/build"
echo "=== PWD=$(pwd) ==="
echo "=== bitbake -e smoke test ==="
MACHINE=zynqmini bitbake -e > /tmp/bb_e.log 2>&1
echo "exit=$?"
tail -4 /tmp/bb_e.log
echo "=== key vars ==="
grep -E '^(MACHINE|SERIAL_CONSOLES|BITSTREAM_PATH|BIF_BITSTREAM_ATTR)=' /tmp/bb_e.log | head -6
grep -E '^MACHINE_FEATURES=' /tmp/bb_e.log | head -2
