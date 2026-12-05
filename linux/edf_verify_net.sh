#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
echo "wic: $(basename "$WIC")"
OFF=$((6291464*512))
sudo umount -q /tmp/w3 2>/dev/null; sudo mkdir -p /tmp/w3
sudo mount -o loop,ro,offset=$OFF "$WIC" /tmp/w3 || exit 1
echo "=== 10-eth0.network ==="
sudo cat /tmp/w3/etc/systemd/network/10-eth0.network 2>/dev/null || echo "  MISSING"
echo "=== sshd enabled? ==="
sudo ls -l /tmp/w3/etc/systemd/system/multi-user.target.wants/sshd.service 2>/dev/null || echo "  not enabled"
echo "=== mini-desktop-session ==="
sudo ls -l /tmp/w3/usr/bin/mini-desktop-session 2>/dev/null || echo "  MISSING"
echo "=== net dir listing ==="
sudo ls -l /tmp/w3/etc/systemd/network/ 2>/dev/null
sudo umount /tmp/w3
echo "=== windows copy ==="
ls -l --time-style=+%H:%M /mnt/c/Users/Simon/Documents/Zynq/edf-linux-disk-image-desktop.wic.xz | awk '{print "  "$5"  "$6}'
