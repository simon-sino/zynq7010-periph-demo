# Zynq mini — Linux bring-up 计划

## 为什么不用 PetaLinux

`amd.com` / `account.amd.com` 本机无论直连还是走 Clash（含 TUN 模式）都超时，官方安装包拿不到。
Zynq-7000 的支持在主线上是完整的，因此走：

| 层 | 来源 | 备注 |
|---|---|---|
| FSBL | 本工程 `vitis/demo_platform/zynq_fsbl` | 已能启动、已能装 bitstream |
| 比特流 | `vivado/design_1_wrapper.bit` | PL 侧设备（HDMI 等）在这里 |
| u-boot | 主线 `u-boot-2024.10`（ftp.denx.de） | 基于 `zynq_zybo_defconfig` |
| 内核 | 主线 `linux-6.6.60`（cdn.kernel.org） | `multi_v7_defconfig` + 本板驱动强制 =y |
| 设备树 | `linux/dts/zynq-zynqmini.dts` | 见下方事实表 |
| rootfs | Ubuntu 24.04 base armhf（tuna）或 buildroot | 先跑通再精简 |
| 构建环境 | WSL2 `zynq`（Ubuntu 22.04，已导入） | 16 核 / 10 GB |

## 板级事实（源：`vivado/ps_config.tcl`，权威）

| 外设 | 连接 | 设备树要点 |
|---|---|---|
| ENET0 | MIO16-27，MDIO MIO52-53 | `phy-mode = "rgmii-id"`，RTL8211E @ MDIO addr 0 |
| USB0 | ULPI，MIO28-39，复位 MIO46 | `dr_mode = "host"`，`usb-nop-xceiv` + `reset-gpios = <&gpio0 46 GPIO_ACTIVE_LOW>` |
| SD0 | MIO40-45 | 无 CD/WP → `broken-cd` + `disable-wp`，`bus-width = <4>` |
| QSPI | MIO1-6，x4 单 SS，W25Q256FV | `jedec,spi-nor` + 分区 |
| UART1 | MIO48-49 | 控制台 `console=ttyPS1,115200` |
| I2C0 | **未在 PS7 里使能**（AT24C08 在 MIO50/51 但没配） | 需要时改 Vivado + 重新生成 ps7_init |
| DDR | 512 MB DDR3L | `memory@0 { reg = <0 0x20000000> }` |

MIO 引脚复用由 FSBL 的 `ps7_init` 和 u-boot 的 `ps7_init_gpl` 完成，和 Xilinx/Avnet 参考板一致，
所以设备树里不写 pinctrl 节点。

## 启动链与 SD 布局

```
QSPI  flash 0x000000: BOOT.bin = FSBL + design_1_wrapper.bit + u-boot.elf
SD   分区1 (FAT32, 64 MB): zImage, zynq-zynqmini.dtb
     分区2 (ext4, 剩余)  : rootfs
```

u-boot 环境变量（写进编译期 CONFIG_BOOTCOMMAND）：

```
mmc dev 0 && fatload mmc 0 0x02000000 zImage &&
fatload mmc 0 0x01f00000 zynq-zynqmini.dtb && bootz 0x02000000 - 0x01f00000
```

SD 卡到手前，可以完全用 JTAG 启动内核做验证（不需要 SD）：
把 `zImage` 放到 `0x00208000`、dtb 到 `0x01f00000`、initramfs 到 `0x10000000`，
`r0=0, r1=0xffffffff, r2=<dtb>`，PC 指向 zImage 入口。

## HDMI：直出 TMDS 板子的通行做法

参考实现（几乎同款板子，Zynq Mini + HDMI 直接接 PL 引脚）：
Habr「Zynq 7000. HDMI для платы Zynq Mini и Linux」，作者结论与做法：

1. PL 里搭 **AXI VDMA（从 DDR 读帧）+ VTC（时序）+ TMDS 串化器**；
   TMDS 串化器可直接用 Digilent `vivado-library` 的 `rgb2dvi`（开源，OSERDESE2 实现，
   和本工程 `hdmi_ref/rtl` 里那套同源思路）。
2. Linux 侧**不写驱动**，用内核自带 `CONFIG_FB_SIMPLE`（simple-framebuffer）：
   ```dts
   reserved-memory {
       #address-cells = <1>; #size-cells = <1>;
       fb_reserved: framebuffer@1e000000 {
           reg = <0x1e000000 0x1c2000>;
           no-map;
       };
   };
   framebuffer@1e000000 {
       compatible = "simple-framebuffer";
       reg = <0x1e000000 0x1c2000>;
       width = <800>; height = <600>; stride = <2400>;
       format = "r8g8b8";
   };
   ```
   再把 `console=tty0` 加上（与 `console=ttyPS1,115200` 并存），fbcon 就把内核日志/登录提示
   画到屏幕上。
3. VDMA/VTC 的寄存器初始化，三种路线任选：
   - 用户态小程序（作者的 `hdmi-init`，~250 行 C，走 `/dev/mem` 直接写 VDMA/VTC 寄存器，init 脚本里跑）；
   - 直接在 u-boot 里初始化一次（更简单，一次性写寄存器即可）；
   - 自写 DRM 驱动（ECC/EDID/切模式，工作量大，先不做）。

本工程的落地顺序：
- 现在这套 `hdmi_ref` 是**固定图案发生器**（已上显示器验证），没有帧缓冲读口；
- 要显示 Linux 控制台，需要把图案发生器换成「VDMA 读 DDR 帧」这一级，其余（TMDS 串化、时序）复用；
- 设备树同时加 `reserved-memory` + `simple-framebuffer` + `console=tty0`。

## 验证顺序

1. 内核 + dtb + u-boot 编译通过（WSL 内）。
2. **JTAG 启动内核**（无 SD）：串口出 `Booting Linux on physical CPU 0x0` → 达到第一个里程碑。
3. 串口 shell 里验：`ip link`/`ping`（以太网）、`lsusb`（USB3320 host）、`cat /proc/mtd`（QSPI）。
4. SD 卡到手：烧 BOOT.bin 进 QSPI、卡上放 zImage/dtb/rootfs，冷启动进系统。
5. HDMI：加 VDMA 一级 → 打开 `console=tty0` → 屏幕上看到登录提示。

## 目录

```
linux/
  setup_wsl.sh       WSL 内一键准备（apt + 源码 + rootfs）
  build_uboot.sh     u-boot（zynq_zybo_defconfig + 本板调整）
  build_kernel.sh    zImage + zynq-zynqmini.dtb
  dts/               设备树源
  out/               构建产物
```
