#!/bin/bash
# Verify the built wic: boot files in partition 1 and the framebuffer DT nodes.
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_verify_image.sh'
set -e
EDF="$HOME/edf"
D="$EDF/build/tmp/deploy/images/zynqmini"
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
echo "=== wic: $WIC ($(du -h "$WIC" | cut -f1)) ==="

MNT=/tmp/wic1
sudo umount -q "$MNT" 2>/dev/null || true
sudo mkdir -p "$MNT"
# partition 1 starts at sector 4096 (wic layout above) -> 4096*512 bytes
sudo mount -o loop,ro,offset=$((4096*512)) "$WIC" "$MNT"

echo "=== partition 1 contents ==="
sudo ls -lh "$MNT" | head -15

echo "=== dtb files ==="
DTB=$(sudo find "$MNT" -name '*.dtb' | head -1)
echo "  using: $DTB"
if [ -n "$DTB" ]; then
    sudo chmod 644 "$DTB" 2>/dev/null || true
    echo "=== framebuffer node in dtb ==="
    dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A8 'simple-framebuffer' || echo "  !! simple-framebuffer NOT FOUND"
    echo "=== reserved-memory ==="
    dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -A6 'reserved-memory' | head -10 || true
    echo "=== ethernet/usb/sd nodes ==="
    dtc -I dtb -O dts "$DTB" 2>/dev/null | grep -E 'phy-handle|broken-cd|usb-phy|ttyPS' | head -6
fi

sudo umount "$MNT"
echo "=== done ==="
