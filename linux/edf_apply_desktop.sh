#!/bin/bash
# Install the desktop / framebuffer bits into the meta-zynqmini layer and switch
# the distro on to "x11".  Idempotent.
#   wsl -d zynq -- su - builder -c 'bash /mnt/c/.../linux/edf_apply_desktop.sh'
set -e
EDF="$HOME/edf"
SRC=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/edf_layer
LAYER="$EDF/build/sources/meta-zynqmini"
LOCAL="$EDF/build/conf/local.conf"

# 1) kernel config fragment
install -d "$LAYER/recipes-kernel/linux/linux-xlnx"
cp -f "$SRC/simplefb.cfg"            "$LAYER/recipes-kernel/linux/linux-xlnx/simplefb.cfg"
cp -f "$SRC/linux-xlnx_%.bbappend"   "$LAYER/recipes-kernel/linux/linux-xlnx_%.bbappend"

# 2) image packages
install -d "$LAYER/recipes-extended/images"
cp -f "$SRC/edf-linux-disk-image.bbappend" "$LAYER/recipes-extended/images/edf-linux-disk-image.bbappend"

# 3) minimal X session recipe
install -d "$LAYER/recipes-graphics/mini-desktop/mini-desktop"
cp -f "$SRC/mini-desktop.bb"         "$LAYER/recipes-graphics/mini-desktop/mini-desktop.bb"
cp -f "$SRC/mini-desktop-session"    "$LAYER/recipes-graphics/mini-desktop/mini-desktop/mini-desktop-session"
rm -f "$LAYER/recipes-graphics/mini-desktop/mini-desktop/xinitrc"

# 4) simple-framebuffer node for the flattened DTS that device-tree.bb compiles
install -d "$LAYER/recipes-bsp/device-tree/device-tree"
install -d "$LAYER/recipes-bsp/device-tree/files"
install -d "$LAYER/recipes-bsp/device-tree/files/amd-edf"
cp -f "$SRC/device-tree.bbappend"   "$LAYER/recipes-bsp/device-tree/device-tree.bbappend"
cp -f "$SRC/zynqmini-fb.dtsi"       "$LAYER/recipes-bsp/device-tree/device-tree/zynqmini-fb.dtsi"
# FILESPATH also probes the distro/machine suffix dir, so provide both
cp -f "$SRC/zynqmini-fb.dtsi"       "$LAYER/recipes-bsp/device-tree/files/zynqmini-fb.dtsi"
cp -f "$SRC/zynqmini-fb.dtsi"       "$LAYER/recipes-bsp/device-tree/files/amd-edf/zynqmini-fb.dtsi"

# 5) network (systemd-networkd + sshd) for the image
install -d "$LAYER/recipes-core/zynqmini-net/zynqmini-net"
cp -f "$SRC/zynqmini-net.bb"          "$LAYER/recipes-core/zynqmini-net/zynqmini-net.bb"
cp -f "$SRC/10-eth0.network"          "$LAYER/recipes-core/zynqmini-net/zynqmini-net/10-eth0.network"

# 6) x11 in DISTRO_FEATURES (needed before parsing, so it goes in local.conf)
if ! grep -q '^DISTRO_FEATURES:append = " x11"' "$LOCAL"; then
    printf '\n# desktop: X11 on the PL framebuffer\nDISTRO_FEATURES:append = " x11"\n' >> "$LOCAL"
fi

echo "== layer tree =="
find "$LAYER" -name '*.bb*' -o -name '*.cfg' -o -name 'xinitrc' | sed 's/^/  /'
echo "== local.conf x11 =="
grep -n 'DISTRO_FEATURES' "$LOCAL" || true
