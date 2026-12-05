#!/bin/bash
# Rebuild the EDF disk image after a device-tree / rootfs recipe change.
# Rule: bitbake must start with CWD inside the Linux filesystem, never /mnt/c
# (DrvFs has no unix sockets -> "Unable to connect to bitbake server").
set -e
cd /home/builder/edf
# shellcheck disable=SC1091
source ./edf-init-build-env >/dev/null 2>&1
cd /home/builder/edf/build
rm -f bitbake.lock bitbake.sock
bitbake edf-linux-disk-image
echo "BITBAKE_DONE"
