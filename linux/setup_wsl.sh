#!/bin/bash
set -e
export DEBIAN_FRONTEND=noninteractive

PROJ=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux
KDIR=$HOME/zynq-src
KVER=6.6.60
UVER=2024.10

echo "== apt (tuna mirror) =="
sed -i 's|http://archive.ubuntu.com|https://mirrors.tuna.tsinghua.edu.cn|g; s|http://security.ubuntu.com|https://mirrors.tuna.tsinghua.edu.cn|g' /etc/apt/sources.list /etc/apt/sources.list.d/*.sources 2>/dev/null || true
apt-get update -qq
apt-get install -y -qq \
    build-essential gcc-arm-linux-gnueabihf libssl-dev libncurses-dev \
    bison flex bc u-boot-tools device-tree-compiler git wget xz-utils \
    cpio kmod rsync qemu-user-static debootstrap mtd-utils \
    python3
apt-get install -y -qq \
    python3-pyelftools android-sdk-libsparse-utils || true

mkdir -p "$KDIR"

echo "== kernel $KVER =="
if [ ! -f "$KDIR/linux-$KVER.tar.xz" ]; then
    wget -q --show-progress -O "$KDIR/linux-$KVER.tar.xz" \
        "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$KVER.tar.xz"
fi
[ -d "$KDIR/linux-$KVER" ] || tar -xf "$KDIR/linux-$KVER.tar.xz" -C "$KDIR"

echo "== u-boot $UVER =="
if [ ! -f "$KDIR/u-boot-$UVER.tar.bz2" ]; then
    wget -q --show-progress -O "$KDIR/u-boot-$UVER.tar.bz2" \
        "https://ftp.denx.de/pub/u-boot/u-boot-$UVER.tar.bz2"
fi
[ -d "$KDIR/u-boot-$UVER" ] || tar -xf "$KDIR/u-boot-$UVER.tar.bz2" -C "$KDIR"

echo "== ubuntu-base armhf rootfs =="
if [ ! -f "$KDIR/ubuntu-base-armhf.tar.gz" ]; then
    wget -q --show-progress -O "$KDIR/ubuntu-base-armhf.tar.gz" \
        "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.1-base-armhf.tar.gz"
fi

echo
echo "== done =="
ls -lh "$KDIR" | sed 's/^/  /'
echo "kernel sources: $KDIR/linux-$KVER"
echo "u-boot sources: $KDIR/u-boot-$UVER"
