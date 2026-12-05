#!/bin/bash
# Build the Linux kernel + our board's DTB for the Zynq mini board.
# multi_v7 covers Zynq-7000; the drivers this board needs are forced to =y so a
# minimal rootfs/initramfs works without module loading.
set -e

KDIR=$HOME/zynq-src
KVER=6.6.60
PROJ=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux
SRC=$KDIR/linux-$KVER
OBJ=$KDIR/linux-build
export CROSS_COMPILE=arm-linux-gnueabihf-
export ARCH=arm

cd "$SRC"
# board dts lives in the project; drop it into the tree (6.6 keeps arm dts under dts/xilinx)
DTSDIR=$SRC/arch/arm/boot/dts/xilinx
if [ -d "$DTSDIR" ]; then
    cp "$PROJ/dts/zynq-zynqmini.dts" "$DTSDIR/"
    grep -q "zynq-zynqmini.dtb" "$DTSDIR/Makefile" || \
        echo "dtb-\$(CONFIG_ARCH_ZYNQ) += zynq-zynqmini.dtb" >> "$DTSDIR/Makefile"
    DTNAME=zynq-zynqmini
else
    cp "$PROJ/dts/zynq-zynqmini.dts" "$SRC/arch/arm/boot/dts/"
    grep -q "zynq-zynqmini.dtb" "$SRC/arch/arm/boot/dts/Makefile" || \
        echo "dtb-\$(CONFIG_ARCH_ZYNQ) += zynq-zynqmini.dtb" >> "$SRC/arch/arm/boot/dts/Makefile"
    DTNAME=zynq-zynqmini
fi

rm -rf "$OBJ"; mkdir -p "$OBJ"
make O="$OBJ" multi_v7_defconfig

CFG="$OBJ/.config"
force() { ./scripts/config --file "$CFG" "$@" ; }
# --- SoC / boot ---
force -e ARCH_ZYNQ -e SOC_ZYNQ -e CACHE_L2X0 -e ARM_ERRATA_754322
force -e ARM_LPAE=n
# --- storage / boot medium ---
force -e MMC -e MMC_SDHCI -e MMC_SDHCI_OF_ARASAN -e MMC_SDHCI_PLTFM -e MMC_BLOCK
force -e MTD -e MTD_SPI_NOR -e SPI -e SPI_CADENCE_QUADSPI -e MTD_CMDLINE_PARTS -e MTD_BLOCK
force -e EXT4_FS -e VFAT_FS -e MSDOS_FS
# --- network: Cadence GEM + RTL8211E ---
force -e NET_VENDOR_CADENCE -e MACB -e MACB_USE_HWSTAMP -e PHYLIB -e REALTEK_PHY -e MDIO_DEVICE
force -e IP_PNP -e IP_PNP_DHCP -e INET
# --- USB host (USB3320 ULPI) ---
force -e USB -e USB_SUPPORT -e USB_EHCI_HCD -e USB_EHCI_HCD_PLATFORM
force -e USB_ULPI -e USB_ULPI_VIEWPORT -e NOP_USB_XCEIV -e USB_STORAGE -e SCSI
# --- console / initramfs ---
force -e SERIAL_8250 -e SERIAL_8250_CONSOLE -e SERIAL_XILINX_PS_UART
force -e BLK_DEV_INITRD -e RD_GZIP -e DEVTMPFS -e DEVTMPFS_MOUNT
make O="$OBJ" olddefconfig

make O="$OBJ" -j"$(nproc)" zImage modules dtbs

mkdir -p "$PROJ/out"
cp "$OBJ/arch/arm/boot/zImage" "$PROJ/out/zImage"
cp "$OBJ/arch/arm/boot/dts/xilinx/$DTNAME.dtb" "$PROJ/out/$DTNAME.dtb" 2>/dev/null || \
    cp "$OBJ/arch/arm/boot/dts/$DTNAME.dtb" "$PROJ/out/$DTNAME.dtb"
ls -lh "$PROJ/out/zImage" "$PROJ/out/$DTNAME.dtb" | sed 's/^/  /'
echo "== kernel done =="
