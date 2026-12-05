SUMMARY = "Network + sshd defaults for the zynq_mini board"
DESCRIPTION = "systemd-networkd config for eth0 (DHCP + link-local fallback) and enables sshd"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://10-eth0.network"

S = "${WORKDIR}"

# The EDF image enables systemd-networkd but ships no .network file, so eth0
# comes up with no address at all. It also ships openssh without enabling sshd.
do_install() {
    install -d ${D}${sysconfdir}/systemd/network
    install -m 0644 ${WORKDIR}/10-eth0.network ${D}${sysconfdir}/systemd/network/10-eth0.network

    install -d ${D}${sysconfdir}/systemd/system/multi-user.target.wants
    ln -sf /lib/systemd/system/sshd.service \
           ${D}${sysconfdir}/systemd/system/multi-user.target.wants/sshd.service
}

FILES:${PN} += "${sysconfdir}/systemd/network ${sysconfdir}/systemd/system"

# systemd-networkd is not a separate package (the binary lives in "systemd"),
# so only sshd needs to be named here.
RDEPENDS:${PN} += "openssh-sshd systemd"
