#!/bin/bash
F=/home/builder/edf/build/sources/meta-zynqmini/conf/dts/zynqmini/cortexa9-linux.dts
echo "file: $(ls -l "$F" | awk '{print $5" bytes  "$6" "$7" "$8}')"
for k in simple-framebuffer reserved-memory broken-cd usb-phy usb-nop-xceiv phy-handle rgmii-id sd1; do
    printf "%-20s %s\n" "$k" "$(grep -c "$k" "$F")"
done
echo "=== chosen ==="
grep -n -A6 "chosen" "$F" | head -12
echo "=== usb@e0002000 ==="
grep -n -A8 "usb@e0002000" "$F" | head -14
echo "=== ethernet@e000b000 ==="
grep -n -A12 "ethernet@e000b000" "$F" | head -18
