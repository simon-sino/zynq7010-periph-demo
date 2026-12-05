#!/bin/bash
M=$(ls -1t /home/builder/edf/build/tmp/deploy/images/zynqmini/edf-linux-disk-image-zynqmini.rootfs-*.manifest | head -1)
echo "manifest: $(basename "$M")"
for p in e2fsprogs-resize2fs e2fsprogs-mke2fs util-linux-fdisk util-linux-sfdisk parted cloud-utils-growpart util-linux-blkid dosfstools; do
    printf "  %-26s %s\n" "$p" "$(grep -c "^$p " "$M")"
done
