#!/bin/bash
# Build u-boot for the Zynq mini board (mainline u-boot, Zynq-7000, no SPL).
# Based on the stock zynq_zybo_defconfig, which is the closest reference board:
# same SoC family, u-boot loads kernel/dtb from the SD card.
set -e

KDIR=$HOME/zynq-src
UVER=2024.10
PROJ=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux
OBJ=$KDIR/u-boot-build
export CROSS_COMPILE=arm-linux-gnueabihf-
export ARCH=arm

cd "$KDIR/u-boot-$UVER"
rm -rf "$OBJ"; mkdir -p "$OBJ"
make O="$OBJ" zynq_zybo_defconfig

# --- board specific tweaks -------------------------------------------------
CONF="$OBJ/.config"
sed -i 's|^CONFIG_DEFAULT_DEVICE_TREE=.*|CONFIG_DEFAULT_DEVICE_TREE="zynq-zynqmini"|' "$CONF"
sed -i 's|^CONFIG_SYS_BOARD=.*|CONFIG_SYS_BOARD="zynq_mini"|' "$CONF" 2>/dev/null || true
# Our flash is the 32 MB W25Q256FV (u-boot's spi-nor ids already cover it).
cat >> "$CONF" <<'EOF'
CONFIG_DISTRO_DEFAULTS=y
CONFIG_BOOTDELAY=2
CONFIG_USE_BOOTCOMMAND=y
CONFIG_BOOTCOMMAND="mmc dev 0 && fatload mmc 0 0x02000000 zImage && fatload mmc 0 0x01f00000 zynq-zynqmini.dtb && bootz 0x02000000 - 0x01f00000"
CONFIG_CMD_FAT=y
CONFIG_CMD_EXT4=y
CONFIG_CMD_MMC=y
CONFIG_CMD_SF=y
CONFIG_CMD_DHCP=y
CONFIG_CMD_PING=y
CONFIG_CMD_TFTPBOOT=y
CONFIG_CMD_FDT=y
CONFIG_OF_LIBFDT=y
CONFIG_SUPPORT_RAW_INITRD=y
CONFIG_MTD=y
CONFIG_DM_SPI_FLASH=y
CONFIG_SPI_FLASH_WINBOND=y
EOF

make O="$OBJ" olddefconfig
make O="$OBJ" -j"$(nproc)" all

python3 "$KDIR/u-boot-$UVER/scripts/mkimage" -T standalone -C none -A arm -O linux -a 0 \
    -e 0 -n "Zynq mini u-boot" -d "$OBJ/u-boot.bin" "$PROJ/out/u-boot.elf" 2>/dev/null || true

mkdir -p "$PROJ/out"
ls -lh "$OBJ/u-boot" "$OBJ/u-boot.bin" 2>/dev/null | sed 's/^/  /'
echo "== u-boot done: $OBJ/u-boot.elf (if produced) / u-boot.bin =="
