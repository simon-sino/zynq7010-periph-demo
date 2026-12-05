#!/bin/bash
# PetaLinux host prerequisites inside the WSL distro (Ubuntu 22.04 = the AMD-supported host
# for PetaLinux 2024.2) + a non-root user, because petalinux-* refuses to run as root.
set -e
export DEBIAN_FRONTEND=noninteractive

echo "== user 'builder' (petalinux refuses root) =="
id builder >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo builder
echo 'builder ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder

echo "== apt mirrors =="
sed -i 's|http://archive.ubuntu.com|https://mirrors.tuna.tsinghua.edu.cn|g; s|http://security.ubuntu.com|https://mirrors.tuna.tsinghua.edu.cn|g' \
    /etc/apt/sources.list /etc/apt/sources.list.d/*.sources 2>/dev/null || true
apt-get update -qq

echo "== PetaLinux 2024.2 host prerequisites =="
apt-get install -y -qq \
    build-essential autoconf automake bison flex gcc g++ gcc-multilib git-core \
    gnupg gperf help2man libc6-dev libglib2.0-dev libncurses5-dev libncursesw5-dev \
    libstdc++6 libtool libtool-bin libssl-dev make net-tools pax python3 python3-pip \
    rsync texinfo sudo tftpd-hpa tftp-hpa xvfb zlib1g-dev libbz2-dev chrpath diffstat \
    iproute2 cpio picocom socat gawk file xz-utils libselinux1 wget unzip uuid-dev \
    libgmp3-dev libmpc-dev lib32z1 dos2unix

echo "== done =="
echo "user: builder (sudo, nopasswd)  uid=$(id -u builder)"
su - builder -c 'echo "  builder shell ok: $(whoami)"'
