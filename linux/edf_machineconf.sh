#!/bin/bash
# EDF step 2: SDT -> Yocto machine configuration for machine "zynqmini".
# Run as builder:  wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_machineconf.sh'
#
# NOTE: edf-init-build-env chdir's into $HOME/edf/build, so every path here is absolute.
set -e
EDF="$HOME/edf"
cd "$EDF"

source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1 || { tail -20 /tmp/edf_init.log; exit 1; }

SDT=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt
LAYER="$EDF/build/sources/meta-zynqmini"
GMC="$EDF/sources/meta-xilinx/meta-xilinx-core/gen-machine-conf/gen-machine-conf"

[ -x "$GMC" ] || { echo "gen-machine-conf not found at $GMC"; exit 1; }
[ -d "$LAYER" ] || bitbake-layers create-layer "$LAYER"
bitbake-layers add-layer "$LAYER" 2>/dev/null || true

"$GMC" parse-sdt \
    --hw-description "$SDT" \
    -c "$LAYER/conf" \
    --machine-name zynqmini \
    -g full

echo "== generated machine conf =="
ls -l "$LAYER/conf/machine/" | sed 's/^/  /'
echo "== zynqmini.conf =="
cat "$LAYER/conf/machine/zynqmini.conf"
