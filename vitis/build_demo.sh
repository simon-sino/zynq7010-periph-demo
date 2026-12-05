#!/bin/bash
# build_demo.sh - rebuild the bare-metal demo app without CMake/ninja.
#
# The Vitis unified IDE drives it through CMake, but the generated build tree
# (build.ninja/CMakeCache) lives outside the project and gets cleaned, so we
# reproduce the two steps from compile_commands.json by hand:
#   * compile demo_main.c with the exact BSP include/flag set
#   * link the objects against libxil.a with lscript.ld
#
# Usage: ./build_demo.sh   (from git-bash; outputs build/demo_app.elf)
set -e

SRC=C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_app/src
PLAT=C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_platform/export/demo_platform/sw/standalone
# real header/library locations inside the platform (export/.../include only has
# the bsp config headers, xil_io.h etc. live in the generated gen_bsp tree)
BSPHDR=C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_platform/ps7_cortexa9_0/standalone/bsp/libsrc/build_configs/gen_bsp/installed_include
BSPLIB=C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_platform/ps7_cortexa9_0/standalone/bsp/lib
LIBSRC=C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_platform/ps7_cortexa9_0/standalone/bsp/libsrc
GCC=C:/AMDDesignTools/2026.1/Vitis/gnu/aarch32/nt/gcc-arm-none-eabi/bin/arm-none-eabi-gcc.exe
OBJCOPY=C:/AMDDesignTools/2026.1/Vitis/gnu/aarch32/nt/gcc-arm-none-eabi/bin/arm-none-eabi-objcopy.exe

# The BSP does not install every header into one tree: cpu-specific ones live in
# libsrc/standalone/src/arm/cortexa9 and each driver keeps its own src/ dir.
# cortexa9 must come first so xtime_l.h resolves to the A9 variant.
BSPINC="-isystem $BSPHDR -isystem $LIBSRC/standalone/src -isystem $LIBSRC/standalone/src/arm/cortexa9"
for d in "$LIBSRC"/*/src; do
    case "$d" in
        */standalone/src) ;;
        *) [ -d "$d" ] && BSPINC="$BSPINC -isystem $d" ;;
    esac
done

INC="-I$SRC $BSPINC -isystem $PLAT/include \
 -isystem C:/AMDDesignTools/2026.1/gnu/aarch32/nt/gcc-arm-none-eabi/x86_64-oesdk-mingw32/usr/lib/arm-xilinx-eabi/gcc/arm-xilinx-eabi/13.4.0/include \
 -isystem C:/AMDDesignTools/2026.1/gnu/aarch32/nt/gcc-arm-none-eabi/x86_64-oesdk-mingw32/usr/lib/arm-xilinx-eabi/gcc/arm-xilinx-eabi/13.4.0/include-fixed \
 -isystem C:/AMDDesignTools/2026.1/Vitis/gnu/aarch32/nt/gcc-arm-none-eabi/aarch32-xilinx-eabi/usr/include"

CFLAGS="-DSDT -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard -MMD -MP \
 -specs=$PLAT/Xilinx.spec -Wall -Wextra -O0 -g3 -U__clang__"

mkdir -p "$SRC/build"
cd "$SRC/build"

echo "[1/2] compile demo_main.c"
"$GCC" $INC $CFLAGS -o demo_main.o -c "$SRC/demo_main.c"

echo "[2/2] link"
"$GCC" -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard -specs=$PLAT/Xilinx.spec -Wl,-T -Wl,"$SRC/lscript.ld" -Wl,-Map,demo_app.map \
  asm_vectors.o cpu_init.o xil-crt0.o demo_main.o \
  -L"$BSPLIB" -Wl,--start-group,-lxil,-lxilstandalone,-lxiltimer,-lgcc,-lc,--end-group \
  -Wl,--no-warn-rwx-segments \
  -o demo_app.elf

"$OBJCOPY" -O binary demo_app.elf demo_app.bin

ls -l demo_app.elf demo_app.bin
echo "BUILD_OK"
