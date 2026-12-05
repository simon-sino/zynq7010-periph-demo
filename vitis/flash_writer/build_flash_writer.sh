#!/bin/bash
# Build the QSPI flash-writer app (PS-only: UART1 + QSPI driver from the BSP).
set -e

VITIS="/c/AMDDesignTools/2026.1/Vitis"
export PATH="$VITIS/gnu/aarch32/nt/gcc-arm-none-eabi/bin:$PATH"

HERE="$(cd "$(dirname "$0")" && pwd -P)"          # .../vitis/flash_writer
PLATFORM="$(cd "$HERE/../demo_platform" && pwd -P)"
BSP="$(cd "$PLATFORM/ps7_cortexa9_0/standalone/bsp" && pwd -P)"
GB="$BSP/libsrc/build_configs/gen_bsp"
SPEC="$(cygpath -m "$BSP/Xilinx.spec")"

cd "$HERE"
mkdir -p build

FLAGS="-DSDT -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard \
-mno-unaligned-access -fno-tree-loop-distribute-patterns -specs=$SPEC -O2 -g"
INC="-I$(cygpath -m "$BSP/include") -I$(cygpath -m "$GB/include") \
-I$(cygpath -m "$BSP/libsrc/standalone/src/arm/cortexa9")"

# same memory layout as the other apps
cp -f "$HERE/../demo_app/src/lscript.ld" ./lscript.ld

echo "== compile =="
arm-none-eabi-gcc $FLAGS $INC -c src/flash_writer.c -o build/flash_writer.o
for f in xil-crt0 cpu_init asm_vectors; do
    arm-none-eabi-gcc $FLAGS $INC -c \
        "$(cygpath -m "$BSP/libsrc/standalone/src/arm/cortexa9/gcc/$f.S")" -o "build/$f.o"
done

echo "== link =="
arm-none-eabi-gcc -DSDT -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard \
    -specs=$SPEC -T lscript.ld -o build/flash_writer.elf \
    build/flash_writer.o build/xil-crt0.o build/cpu_init.o build/asm_vectors.o \
    -Wl,--start-group \
    "$(cygpath -m "$BSP")/lib/libxilstandalone.a" \
    "$(cygpath -m "$BSP")/lib/libxiltimer.a" \
    "$(cygpath -m "$BSP")/lib/libxil.a" \
    -lc -lgcc \
    -Wl,--end-group

arm-none-eabi-size build/flash_writer.elf
echo "== done: $HERE/build/flash_writer.elf =="
