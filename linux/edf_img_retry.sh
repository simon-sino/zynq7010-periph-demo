#!/bin/bash
cd "$HOME/edf"
source "$HOME/edf/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$HOME/edf/build"
echo "=== IMAGE_INSTALL contains? ==="
MACHINE=zynqmini bitbake -e edf-linux-disk-image 2>/dev/null | grep -oE 'IMAGE_INSTALL="[^"]*"' | head -1 | tr ' ' '\n' | grep -E 'zynqmini-net|mini-desktop|twm' 
echo "=== build ==="
MACHINE=zynqmini bitbake edf-linux-disk-image > /tmp/img_build.log 2>&1
echo "exit=$?"
echo "--- errors ---"
grep -E "ERROR|error:|conflicts|Failed" /tmp/img_build.log | head -12
echo "--- tail ---"
tail -5 /tmp/img_build.log
echo "=== newest wic ==="
ls -lt --time-style=+%H:%M "$HOME"/edf/build/tmp/deploy/images/zynqmini/*.wic.xz | head -2
