#!/bin/bash
# Final check + copy the desktop artifacts out to Windows.
set -e
D="$HOME/edf/build/tmp/deploy/images/zynqmini"
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
OUT=/mnt/c/Users/Simon/Documents/Zynq

echo "=== artifacts ==="
ls -lhL "$D/boot.bin" "$WIC" "$WIC.xz" | awk '{print "  "$5"  "$NF}'

echo "=== partition 1 listing (mtools) ==="
if ! command -v mdir >/dev/null; then
    echo "  (mtools missing, installing)"
    sudo apt-get install -y -qq mtools >/dev/null 2>&1 || true
fi
if command -v mdir >/dev/null; then
    mdir -i "$WIC"@@2097152 ::/ 2>&1 | head -20 || echo "  mdir failed"
else
    echo "  mtools unavailable"
fi

echo "=== copy to Windows ==="
cp -f "$D/boot.bin" "$OUT/boot-fb-desktop.bin"
cp -f "$WIC.xz"     "$OUT/edf-linux-disk-image-desktop.wic.xz"
cp -f "$WIC.bmap"   "$OUT/edf-linux-disk-image-desktop.wic.bmap" 2>/dev/null || true
ls -lh "$OUT"/boot-fb-desktop.bin "$OUT"/edf-linux-disk-image-desktop.wic.xz | awk '{print "  "$5"  "$NF}'
echo "=== done ==="
