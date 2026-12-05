#!/bin/bash
L=$HOME/edf/build/sources/meta-zynqmini
echo "=== layer files ==="
find "$L" -name 'zynqmini-net*' -o -name '10-eth0.network' | sed 's/^/  /'
echo "=== recipe visible to bitbake? ==="
cd "$HOME/edf"
source "$HOME/edf/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$HOME/edf/build"
MACHINE=zynqmini bitbake-layers show-recipes zynqmini-net 2>&1 | tail -6
echo "=== is it in IMAGE_INSTALL? ==="
MACHINE=zynqmini bitbake -e edf-linux-disk-image 2>/dev/null | grep -E '^(IMAGE_INSTALL=)' | tr ' ' '\n' | grep -E 'zynqmini-net|mini-desktop|twm|xserver' | head -6
echo "=== newest wic ==="
ls -lt --time-style=+%H:%M "$HOME"/edf/build/tmp/deploy/images/zynqmini/*.wic | head -3
