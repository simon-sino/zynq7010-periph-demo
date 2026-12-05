#!/bin/bash
# Build the desktop disk image (X11 + matchbox + simplefb) for zynqmini.
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_image_desktop.sh'
set -e
EDF="$HOME/edf"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1
cd "$EDF/build"

echo "=== bitbake edf-linux-disk-image (x11) ==="
MACHINE=zynqmini bitbake edf-linux-disk-image 2>&1 | tail -25

echo "=== deployed images ==="
ls -lh "$EDF/build/tmp/deploy/images/zynqmini/"*.wic* 2>/dev/null
echo "=== partition layout ==="
WIC=$(ls -1t "$EDF"/build/tmp/deploy/images/zynqmini/*.wic 2>/dev/null | head -1)
if [ -n "$WIC" ]; then
    wic ls "$WIC" 2>/dev/null | head -8
    echo "--- boot partition files ---"
    wic ls "$WIC":1 2>/dev/null | head -10
fi
