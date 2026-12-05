#!/bin/bash
# EDF step 1: hardware description (XSA -> SDT) for our board as user 'builder'.
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_sdtgen.sh'
set -e
cd "$HOME/edf"

# NOTE: redirect, do NOT pipe - piping runs the source in a subshell and loses PATH.
source edf-init-build-env > /tmp/edf_init.log 2>&1 || { tail -20 /tmp/edf_init.log; exit 1; }
echo "bitbake         : $(command -v bitbake)"
echo "sdtgen          : $(command -v sdtgen)"
echo "gen-machine-conf: $(command -v gen-machine-conf)"

XSA=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynqmini.xsa
mkdir -p hw_project_sdt
cp -f "$XSA" ./zynqmini.xsa
ls -lh zynqmini.xsa | sed 's/^/  /'

echo "== sdtgen (pass 1: plain XSA) =="
sdtgen <<'EOF'
set_dt_param -xsa ./zynqmini.xsa
set_dt_param -dir ./hw_project_sdt
generate_sdt
exit
EOF

echo "== generated =="
find hw_project_sdt -maxdepth 2 -type f | head -30 | sed 's/^/  /'
