#!/bin/bash
WIC=$(ls -1t /home/builder/edf/build/tmp/deploy/images/zynqmini/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
echo "=== boot.scr content (mkimage payload) ==="
rm -rf /tmp/w1 && mkdir -p /tmp/w1
mcopy -i "$WIC"@@4096 ::/boot.scr /tmp/w1/ 2>/dev/null
ls -l /tmp/w1
# skip the 64-byte uImage header
dd if=/tmp/w1/boot.scr of=/tmp/w1/boot.txt bs=64 skip=1 2>/dev/null
echo "--- commands ---"
cat /tmp/w1/boot.txt

echo
echo "=== rootfs partition 3: kernel + dtb in /boot? ==="
OFF=$((6291464*512))
sudo umount -q /tmp/w3 2>/dev/null || true
sudo mkdir -p /tmp/w3
sudo mount -o loop,ro,offset=$OFF "$WIC" /tmp/w3 2>/dev/null && {
    sudo ls -l /tmp/w3/boot 2>/dev/null | head -12
    echo "--- uImage? ---"
    sudo find /tmp/w3 -maxdepth 2 -name 'uImage*' -o -maxdepth 2 -name '*.dtb' 2>/dev/null | head -8
    sudo umount /tmp/w3
} || echo "  (mount failed)"
