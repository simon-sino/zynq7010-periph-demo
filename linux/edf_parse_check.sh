#!/bin/bash
# Show the real parse errors for the device-tree bbappend.
cd "$HOME/edf"
source "$HOME/edf/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$HOME/edf/build"
echo "=== layer bbappend files ==="
ls -l "$HOME/edf/build/sources/meta-zynqmini/recipes-bsp/device-tree/" 2>/dev/null
ls -l "$HOME/edf/build/sources/meta-zynqmini/recipes-bsp/device-tree/device-tree/" 2>/dev/null
echo "=== parse ==="
MACHINE=zynqmini bitbake -p 2>&1 | grep -A8 -E "ERROR" | head -40
