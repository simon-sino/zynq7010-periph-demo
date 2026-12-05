SUMMARY = "Minimal X session for the zynq_mini PL framebuffer"
DESCRIPTION = "Installs /etc/X11/xinit/xinitrc: matchbox window manager + xterm on /dev/fb0"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://mini-desktop-session \
           file://mini-desktop.service \
           file://mini-desktop-fix.conf \
           file://zz-zynqmini-fb-tmpfiles.conf \
"

S = "${WORKDIR}"

inherit systemd

# NOTE: do not install /etc/X11/xinit/xinitrc - that path belongs to the xinit
# package, and owning it twice makes do_rootfs abort with
#   "file /etc/X11/xinit/xinitrc conflicts between attempted installs of
#    mini-desktop and xinit"
# The session is a standalone script: startx /usr/bin/mini-desktop-session
do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${WORKDIR}/mini-desktop-session ${D}${bindir}/mini-desktop-session

    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/mini-desktop.service ${D}${systemd_system_unitdir}/mini-desktop.service

    # /var/log and /tmp/.X11-unix must exist before X starts (see the conf file)
    install -d ${D}${systemd_system_unitdir}/mini-desktop.service.d
    install -m 0644 ${WORKDIR}/mini-desktop-fix.conf \
        ${D}${systemd_system_unitdir}/mini-desktop.service.d/fix.conf

    install -d ${D}${nonarch_libdir}/tmpfiles.d
    install -m 0644 ${WORKDIR}/zz-zynqmini-fb-tmpfiles.conf \
        ${D}${nonarch_libdir}/tmpfiles.d/zz-zynqmini-fb.conf
}

FILES:${PN} += "${bindir}/mini-desktop-session \
                ${systemd_system_unitdir}/mini-desktop.service \
                ${systemd_system_unitdir}/mini-desktop.service.d/fix.conf \
                ${nonarch_libdir}/tmpfiles.d/zz-zynqmini-fb.conf \
"

SYSTEMD_SERVICE:${PN} = "mini-desktop.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

RDEPENDS:${PN} += "xinit icewm xterm xserver-xorg xf86-video-fbdev"
