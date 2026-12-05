#!/bin/bash
# EDF step 2b: apply our board overrides to the generated machine layer and
# select MACHINE=zynqmini in local.conf.  Idempotent.
# Run as builder:  wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_apply_overrides.sh'
set -e
EDF="$HOME/edf"
SRC=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/edf_layer
LAYER="$EDF/build/sources/meta-zynqmini"
CONF="$LAYER/conf/machine/zynqmini.conf"
LOCAL="$EDF/build/conf/local.conf"

# 1) board overrides .inc into the layer
mkdir -p "$LAYER/conf/machine/include"
cp -f "$SRC/zynqmini-board.inc" "$LAYER/conf/machine/include/zynqmini-board.inc"

# 2) require it from the machine conf (last, so it wins over the '?' defaults)
if ! grep -q 'zynqmini-board.inc' "$CONF"; then
    printf '\n# board specific overrides (console UART1, rootfs partition)\nrequire conf/machine/include/zynqmini-board.inc\n' >> "$CONF"
fi

# 3) default MACHINE
if grep -q '^MACHINE ??= "qemuarm64"' "$LOCAL"; then
    sed -i 's/^MACHINE ??= "qemuarm64"/MACHINE = "zynqmini"/' "$LOCAL"
elif grep -q '^MACHINE ' "$LOCAL"; then
    sed -i 's/^MACHINE .*/MACHINE = "zynqmini"/' "$LOCAL"
else
    printf 'MACHINE = "zynqmini"\n' >> "$LOCAL"
fi

echo "== local.conf =="
grep -nE '^MACHINE|^DISTRO' "$LOCAL"
echo "== machine conf tail =="
tail -6 "$CONF"
echo "== include =="
cat "$LAYER/conf/machine/include/zynqmini-board.inc"
