#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
MAN=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.manifest 2>/dev/null | head -1)

echo "=== manifest: $MAN ==="
if [ -n "$MAN" ]; then
    echo "total packages: $(wc -l < "$MAN")"
    echo "--- X11 / desktop ---"
    grep -E '^(xserver-xorg|xf86-video|xinit|xauth|xterm|twm|font-|mini-desktop|libx)' "$MAN" | head -20
    echo "--- kernel ---"
    grep -E '^(kernel|linux-xlnx|kernel-module|kernel-image|kernel-devicetree)' "$MAN" | head -12
    echo "--- init / core ---"
    grep -E '^(systemd|busybox|base-files|packagegroup-core-boot|sysvinit)' "$MAN" | head -10
    echo "--- networking / ssh ---"
    grep -E '^(openssh|dropbear|dhcp|connman|systemd-networkd|iproute|iptables|ethtool)' "$MAN" | head -12
    echo "--- runtime/lang ---"
    grep -E '^(python3-[0-9]|perl-[0-9]|bash|libstdc|glibc)' "$MAN" | head -8
fi

echo
echo "=== rootfs partition 3 ==="
OFF=$((6291464*512))
sudo umount -q /tmp/w3 2>/dev/null || true
sudo mkdir -p /tmp/w3
if sudo mount -o loop,ro,offset=$OFF "$WIC" /tmp/w3 2>/dev/null; then
    echo "used: $(sudo du -sh /tmp/w3 2>/dev/null | cut -f1)"
    echo "--- top level ---"
    sudo ls /tmp/w3
    echo "--- /boot ---"
    sudo ls -l /tmp/w3/boot | head -8
    echo "--- users with shells ---"
    sudo awk -F: '$7 ~ /(sh|bash)$/ {print "  "$1" uid="$3" "$7}' /tmp/w3/etc/passwd | head -8
    echo "--- enabled services ---"
    sudo ls /tmp/w3/etc/systemd/system/multi-user.target.wants/ 2>/dev/null | head -14
    echo "--- network config ---"
    sudo ls /tmp/w3/etc/systemd/network/ 2>/dev/null | head -6
    sudo cat /tmp/w3/etc/hostname 2>/dev/null
    echo "--- fstab ---"
    sudo cat /tmp/w3/etc/fstab 2>/dev/null | head -6
    echo "--- kernel modules present (mmc/usb/net) ---"
    sudo find /tmp/w3/lib/modules -name '*.ko*' 2>/dev/null | sed 's#.*/##' | grep -E 'macb|sdhci|usb|ulpi|chipidea|zynq' | head -12
    sudo umount /tmp/w3
else
    echo "  (mount failed)"
fi
