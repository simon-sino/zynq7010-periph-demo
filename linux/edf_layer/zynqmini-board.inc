# Zynq mini board specifics that gen-machine-conf cannot infer from the XSA.
# Required from conf/machine/zynqmini.conf (see edf_apply_overrides.sh).

# Console is UART1 (MIO48/49) -> ttyPS1. gen-machine-conf assumes ttyPS0 (UART0).
SERIAL_CONSOLES = "115200;ttyPS1"

# --- bitstream goes INTO boot.bin (FSBL programs the PL) ---------------------
# gen-machine-conf sets MACHINE_FEATURES += "fpga-overlay", and xilinx-bootbin.bb
# reads that as "PL is loaded by Linux later":
#     BIF_BITSTREAM_ATTR ?= "${@contains('MACHINE_FEATURES','fpga-overlay','','bitstream')}"
# so boot.bin ends up with no .bit at all and the PL stays unprogrammed until
# userspace. For a display we want the scanout running from power-on, so drop the
# feature and point the bitstream recipe straight at the .bit inside the SDT.
MACHINE_FEATURES:remove = "fpga-overlay"

BITSTREAM_PATH_DEPENDS = "sdt-artifacts"
BITSTREAM_PATH_DIR = "${RECIPE_SYSROOT}${datadir}/sdt/${MACHINE}"
BITSTREAM_PATH = "${BITSTREAM_PATH_DIR}/zynqmini_fb.bit"

# Kernel command line used by the u-boot boot script (u-boot-xlnx-uenv.bb).
# Upstream default is "console=ttyPS0,115200 root=/dev/mmcblk0p2"; both wrong here:
#   - our console is UART1 -> ttyPS1
#   - edf-disk-single-rootfs.wks puts the ext4 rootfs in partition 3
#     (1 = esp/vfat boot files, 2 = storage/vfat, 3 = root)
# Using LABEL=root keeps it correct if the partition order ever changes.
KERNEL_BOOTARGS:zynq = "earlyprintk console=ttyPS1,115200 root=LABEL=root rw rootwait"
