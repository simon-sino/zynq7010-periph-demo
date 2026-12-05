#!/bin/bash
# EDF step 2 (v2): SDT -> Yocto machine configuration for machine "zynqmini".
# Run as builder:  wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_machineconf2.sh'
#
# edf-init-build-env chdir's into $HOME/edf/build, so we keep the hw description
# INSIDE the build dir and pass a RELATIVE path: an absolute /mnt/c path makes
# gen-machine-conf copy it to build/hw-description/<machine>/mnt/c/... and the
# lopper cpp include paths then break.
set -e
EDF="$HOME/edf"
cd "$EDF"
source "$EDF/edf-init-build-env" > /tmp/edf_init.log 2>&1 || { tail -20 /tmp/edf_init.log; exit 1; }

SDT_SRC=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt
HWD="$EDF/build/hw_project_sdt"
LAYER="$EDF/build/sources/meta-zynqmini"
GMC="$EDF/sources/meta-xilinx/meta-xilinx-core/gen-machine-conf/gen-machine-conf"

rm -rf "$HWD" "$EDF/build/hw-description/zynqmini"
mkdir -p "$HWD"
cp -r "$SDT_SRC"/. "$HWD"/
echo "== hw description =="
ls "$HWD" | sed 's/^/  /'

[ -x "$GMC" ] || { echo "gen-machine-conf not found at $GMC"; exit 1; }
[ -d "$LAYER" ] || bitbake-layers create-layer "$LAYER"
bitbake-layers add-layer "$LAYER" 2>/dev/null || true

cd "$EDF/build"
"$GMC" parse-sdt \
    --hw-description hw_project_sdt \
    -c "$LAYER/conf" \
    --machine-name zynqmini \
    -g full

echo "== generated machine conf =="
ls -l "$LAYER/conf/machine/" | sed 's/^/  /'
echo "== zynqmini.conf =="
cat "$LAYER/conf/machine/zynqmini.conf"
