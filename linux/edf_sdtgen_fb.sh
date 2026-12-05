#!/bin/bash
# EDF step: new fb XSA -> SDT, for the design_fb (framebuffer scanout) hardware.
#   wsl -d zynq -u builder -- bash -lc 'bash /mnt/c/.../linux/edf_sdtgen_fb.sh'
set -e
cd "$HOME/edf"
# shellcheck disable=SC1091
source edf-init-build-env > /tmp/edf_init_fb.log 2>&1 || { tail -20 /tmp/edf_init_fb.log; exit 1; }

XSA=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynqmini_fb.xsa
rm -rf hw_project_sdt_fb
mkdir -p hw_project_sdt_fb
cp -f "$XSA" ./zynqmini_fb.xsa
ls -lh zynqmini_fb.xsa | sed 's/^/  /'

sdtgen <<'EOF'
set_dt_param -xsa ./zynqmini_fb.xsa
set_dt_param -dir ./hw_project_sdt_fb
generate_sdt
exit
EOF

echo "== generated files =="
ls hw_project_sdt_fb | head -20

# copy back into the project so edf_bootbin_with_bit.sh can pick it up
echo "== sync to project =="
rm -rf /mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt_fb_new
mkdir -p /mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt_fb_new
cp -r hw_project_sdt_fb/. /mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/sdt_fb_new/
echo "SDTGEN_FB_DONE"
