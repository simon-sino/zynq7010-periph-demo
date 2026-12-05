#!/bin/bash
D=/home/builder/edf/build/tmp/deploy/images/zynqmini
WIC=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
MAN=$(ls -1t "$D"/edf-linux-disk-image-zynqmini.rootfs-*.manifest | head -1)

echo "=== desktop packages really in the image? ==="
for p in xserver-xorg xf86-video-fbdev xinit xauth xterm twm mini-desktop xkeyboard-config libxfont2 libpciaccess; do
    n=$(grep -c "^$p " "$MAN")
    printf "  %-24s %s\n" "$p" "$([ "$n" -gt 0 ] && echo YES || echo no)"
done
echo "=== services / remote access ==="
for p in openssh dropbear ssh avahi chrony ntp systemd-timesyncd dhcp-client connman networkmanager; do
    n=$(grep -c "^$p" "$MAN")
    printf "  %-20s %s\n" "$p" "$([ "$n" -gt 0 ] && echo YES || echo no)"
done
echo "=== package groups installed ==="
grep -E '^(packagegroup|edf-linux)' "$MAN" | awk '{print "  "$1}' | head -12

OFF=$((6291464*512))
sudo umount -q /tmp/w3 2>/dev/null || true
sudo mkdir -p /tmp/w3
sudo mount -o loop,ro,offset=$OFF "$WIC" /tmp/w3 || exit 1
echo
echo "=== /boot ==="
sudo ls -l /tmp/w3/boot | head -8
echo "=== users with shell ==="
sudo awk -F: '$7 ~ /(sh|bash)$/ {print "  "$1" uid="$3" "$7}' /tmp/w3/etc/passwd | head -8
echo "=== shadow for amd-edf/root (locked?) ==="
sudo awk -F: '$1=="root" || $1=="amd-edf" {print "  "$1": "$2}' /tmp/w3/etc/shadow | cut -c1-40
echo "=== enabled services ==="
sudo ls /tmp/w3/etc/systemd/system/multi-user.target.wants/ 2>/dev/null | head -12
echo "=== network ==="
sudo ls /tmp/w3/etc/systemd/network/ 2>/dev/null | head -5
printf "  hostname: "; sudo cat /tmp/w3/etc/hostname 2>/dev/null
echo "=== fstab ==="
sudo head -5 /tmp/w3/etc/fstab
echo "=== relevant kernel modules ==="
sudo find /tmp/w3/lib/modules -name '*.ko*' 2>/dev/null | sed 's#.*/##' | grep -E '^(macb|sdhci|usb|ulpi|chipidea|zynq|cadence|i2c)' | head -12
sudo umount /tmp/w3
