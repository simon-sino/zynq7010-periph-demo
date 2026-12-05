#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
MAN=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.manifest | head -1)
echo "=== network stack in manifest ==="
grep -E '^(systemd-networkd|dhcpcd|dhcp-client|ifupdown|systemd-resolved|wpa-supplicant|iwd)' "$MAN" | awk '{print "  "$1}' | head -10
echo "=== sshd ==="
grep -c '^openssh-sshd ' "$MAN"
OFF=$((6291464*512)); sudo umount -q /tmp/w3 2>/dev/null; sudo mkdir -p /tmp/w3
sudo mount -o loop,ro,offset=$OFF "$WIC" /tmp/w3 || exit 1
echo "=== all enabled units ==="
sudo ls /tmp/w3/etc/systemd/system/multi-user.target.wants/ | tr '\n' ' '
echo
echo "=== ssh host keys present? ==="
sudo ls /tmp/w3/etc/ssh/ 2>/dev/null | head -8
echo "=== /etc/systemd/network ==="
sudo ls -l /tmp/w3/etc/systemd/network/ 2>/dev/null || echo "  (missing: no auto IP config)"
echo "=== any networkd config elsewhere ==="
sudo find /tmp/w3/etc -maxdepth 3 -name '*.network' 2>/dev/null | head -5
sudo umount /tmp/w3
