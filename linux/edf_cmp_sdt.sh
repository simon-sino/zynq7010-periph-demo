#!/bin/bash
# Compare the SDT files: what bitbake has vs what we generated.
S=/home/builder/edf/build/tmp/work/zynqmini-amd-linux-gnueabi/device-tree/1.0/recipe-sysroot/usr/share/sdt/zynqmini
H=/home/builder/edf/build/hw_project_sdt
N=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt_fb

echo "=== mtimes (sysroot / hw_project_sdt / sdt_fb) ==="
for f in system-top.dts zynqmini.dtsi; do
    echo "-- $f"
    ls -lL --time-style=+%H:%M "$S/$f" "$H/$f" "$N/$f" 2>/dev/null | awk '{print "   "$NF"  "$6" "$7}'
    echo "   sysroot include?  $(grep -c 'zynqmini.dtsi' "$S/$f" 2>/dev/null)"
    echo "   hw_sdt  include?  $(grep -c 'zynqmini.dtsi' "$H/$f" 2>/dev/null)"
done

echo "=== sysroot system-top.dts tail ==="
tail -4 "$S/system-top.dts"

echo "=== md5 compare ==="
md5sum "$S/system-top.dts" "$H/system-top.dts" "$N/system-top.dts" 2>/dev/null
