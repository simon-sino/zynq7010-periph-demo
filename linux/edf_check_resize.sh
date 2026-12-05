#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
OFF=$((6291464*512))
sudo umount -q /tmp/w3 2>/dev/null; sudo mkdir -p /tmp/w3
sudo mount -o loop,ro,offset=$OFF "$WIC" /tmp/w3 || exit 1
for b in resize2fs sfdisk fdisk parted e2fsck mountpoint; do
    p=$(sudo find /tmp/w3/sbin /tmp/w3/usr/sbin /tmp/w3/bin /tmp/w3/usr/bin -maxdepth 1 -name "$b" 2>/dev/null | head -1)
    printf "  %-12s %s\n" "$b" "${p:-MISSING}"
done
echo "=== growfs unit ==="
sudo ls -l /tmp/w3/usr/lib/systemd/system/systemd-growfs*.service 2>/dev/null | head -3
sudo ls -l /tmp/w3/etc/systemd/system/*.wants/systemd-growfs-root.service 2>/dev/null
sudo umount /tmp/w3
