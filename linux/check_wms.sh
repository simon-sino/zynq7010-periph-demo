#!/bin/bash
# Which desktop / window-manager recipes does this EDF layer set actually provide?
# (Zynq-7010 + software rendering: we want something light but with a taskbar.)
set -e
cd /home/builder/edf
# shellcheck disable=SC1091
source ./edf-init-build-env >/dev/null 2>&1
cd /home/builder/edf/build
for r in icewm fluxbox openbox jwm matchbox-window-manager twm xfce4-session lxqt-session xfwm4 lxpanel tint2 pcmanfm pcmanfm-qt thunar xterm rxvt-unicode; do
    if bitbake -e "$r" >/dev/null 2>&1; then echo "OK   $r"; else echo "MISS $r"; fi
done
