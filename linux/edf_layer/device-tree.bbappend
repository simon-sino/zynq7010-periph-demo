# Feed the simple-framebuffer node into the flattened DTS that device-tree.bb
# compiles. gen-machine-conf/lopper drops extra children of /chosen, so the node
# cannot come from the board overlay (see zynqmini-fb.dtsi for the details).
#
# EXTRA_DT_INCLUDE_FILES is the recipe's own hook: it copies the file into
# DT_FILES_PATH and appends a #include to BASE_DTS.

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRC_URI:append = " file://zynqmini-fb.dtsi"
EXTRA_DT_INCLUDE_FILES:append = " zynqmini-fb.dtsi"
