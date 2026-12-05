#!/bin/bash
WIC=$(ls -1t /home/builder/edf/build/tmp/deploy/images/zynqmini/edf-linux-disk-image-zynqmini.rootfs-*.wic | head -1)
echo "wic: $WIC"
command -v mdir >/dev/null || sudo apt-get install -y -qq mtools >/dev/null 2>&1

echo "=== partition 1 (offset 4096) ==="
mdir -i "$WIC"@@4096 ::/ 2>&1 | head -20

echo "=== extract + verify the dtb from partition 1 ==="
rm -rf /tmp/w1 && mkdir -p /tmp/w1
mcopy -i "$WIC"@@4096 ::/cortexa9-linux.dtb /tmp/w1/ 2>/dev/null \
  || mcopy -i "$WIC"@@4096 ::/*.dtb /tmp/w1/ 2>/dev/null \
  || echo "  (dtb copy failed, listing above shows real names)"
ls -l /tmp/w1 2>/dev/null
for f in /tmp/w1/*.dtb; do
    [ -e "$f" ] || continue
    echo "--- $f"
    dtc -I dtb -O dts "$f" 2>/dev/null | grep -A6 simple-framebuffer | head -9
done
