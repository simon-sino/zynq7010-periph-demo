# Add the framebuffer / simple-framebuffer options to linux-xlnx.
# linux-xlnx.inc already consumes *.cfg files listed in SRC_URI
# (that is how file://linux-optee.cfg is wired), so a plain SRC_URI entry works.

FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

SRC_URI += "file://simplefb.cfg"
