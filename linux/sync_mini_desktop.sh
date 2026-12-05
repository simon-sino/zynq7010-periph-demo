#!/bin/bash
# Copy the desktop recipe + its data files from the Windows project into the
# EDF layer.  Must be a script file: `$VAR` inside a WSL one-liner gets expanded
# by the Windows shell before WSL ever sees it.
set -e
SRC=/mnt/c/Users/Simon/Documents/Zynq/zynq7010_periph_demo/linux/edf_layer
DST=/home/builder/edf/build/sources/meta-zynqmini/recipes-graphics/mini-desktop
cp -v "$SRC/mini-desktop.bb"                      "$DST/mini-desktop.bb"
cp -v "$SRC/mini-desktop-session"                 "$DST/mini-desktop/mini-desktop-session"
cp -v "$SRC/mini-desktop.service"                 "$DST/mini-desktop/mini-desktop.service"
cp -v "$SRC/mini-desktop-fix.conf"                "$DST/mini-desktop/mini-desktop-fix.conf"
cp -v "$SRC/zz-zynqmini-fb-tmpfiles.conf"         "$DST/mini-desktop/zz-zynqmini-fb-tmpfiles.conf"
ls -l "$DST/mini-desktop/"
