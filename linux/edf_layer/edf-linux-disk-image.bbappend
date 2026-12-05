# Desktop packages for the framebuffer.
# No GPU on Zynq-7010: X11 with the fbdev driver (software rendering only),
# IceWM as window manager, xterm as the visible application.
#
# Requires DISTRO_FEATURES to contain "x11" (set in local.conf by
# edf_apply_desktop.sh).

IMAGE_INSTALL:append = " \
    xserver-xorg \
    xf86-video-fbdev \
    xinit \
    xauth \
    xset \
    links-x11 \
    xterm \
    twm \
    font-misc-misc \
    mini-desktop \
    zynqmini-net \
    e2fsprogs-resize2fs \
    e2fsprogs-e2fsck \
    procps \
    util-linux-blkid \
    memtester \
"

# Serial debugging needs a login.  The generated image locks root (no password in
# /etc/shadow), so "amd-edf login:" rejects everything and the console is useless
# for inspecting the desktop / repart.  Blank root password, dev board only.
inherit extrausers
EXTRA_USERS_PARAMS:append = " usermod -p '' root;"

# systemd-repart grows the root partition (see /etc/repart.d/25-rootfs.conf), but
# it only runs once per boot and needs the kernel to have seen the new partition
# size - make sure the resize tooling and udev settle first.
ROOTFS_POSTPROCESS_COMMAND:append = " enable_serial_getty mask_wireless; "
enable_serial_getty() {
    ln -sf /usr/lib/systemd/system/serial-getty@.service \
           ${IMAGE_ROOTFS}/etc/systemd/system/getty.target.wants/serial-getty@ttyPS0.service
}

# No wireless hardware on this board, but the image pulls in iwd/wpa_supplicant:
# they retry forever and flush "[FAILED] Failed to start Wireless service" over
# the console (and the framebuffer console), burying real errors.
mask_wireless() {
    for u in iwd.service wpa_supplicant.service wpa_supplicant-nl80211@.service; do
        if [ -e ${IMAGE_ROOTFS}${systemd_system_unitdir}/$u ]; then
            ln -sf /dev/null ${IMAGE_ROOTFS}/etc/systemd/system/$u
        fi
    done
}
