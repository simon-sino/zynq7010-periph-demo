# zynq7010-periph-demo

自定义 Zynq-7010 板（`xc7z010clg400-3`）的外设 bring-up 与 Linux 桌面移植工程。
包含硬件工程、裸机自检程序、EDF( Yocto ) Linux 构建脚本、原理图/网表/器件规格书和全部实测记录。

> **硬件来源 / Hardware credit**
> 本板的原理图、PCB 与硬件设计**并非本人原创**。原作者为立创开源硬件平台（OSHWHub）用户
> **yydsdx**，项目名 **`zynq_mini_pi_S`**。
> ⚠️ **原项目已下架**，在 OSHWHub 上公开搜索已无法找到；目前可访问的同源（分支/复用）项目为
> **[abuzzharobr9999 / zynq7-pi](https://oshwhub.com/abuzzharobr9999/zynq7-pi)**。
> 本仓库 `docs/hardware/` 下的原理图/PCB/网表来自该项目资料，版权归原作者所有。
>
> **软件来源 / Software credit**
> 本仓库的软件部分 —— Vivado 工程与自写 HDMI TX RTL、约束、Tcl 流程，Vitis 裸机自检程序，
> EDF Linux 层/设备树/构建与诊断脚本，以及全部文档 —— 由 **Hermes Agent**（Nous Research）
> 在模型 **deepseek-flash** 驱动下、按板卡所有者的指令完成。
> 如需转载或商用硬件设计，请遵循原项目在 OSHWHub 上的授权条款并注明原作者。


## 硬件

| 项目 | 型号 / 说明 |
|---|---|
| FPGA/SoC | Xilinx Zynq-7010，`xc7z010clg400-3`（-3 速度等级） |
| DDR3L | `M15T4G16256A-DEBG2C`，512 MB，1866 颗粒按 JEDEC 1066 档运行 |
| 以太网 | RTL8211E-VB-CG，RGMII 接 PS GEM0 |
| USB | USB3320C-EZK ULPI PHY + 板载 4 口 hub |
| 存储 | SD 卡（SDHCI 0）、QSPI Flash（x4） |
| 显示 | PL 侧 TMDS 输出，1280×720p @ 73.75 MHz 像素时钟 |
| 调试串口 | UART1 `0xE0001000` → CH340E → COM3，115200 8N1 |
| 供电域 | 3V3: bank0/13/34/35/500 · 1V8: bank501 · 1V35: bank502 (DDR) |

引脚与电平的权威表见 [`docs/hardware/板子IO分配.xlsx`](docs/hardware/)，完整原理图/PCB/网表也在同目录。

## 目录结构

```
docs/
  hardware/      原理图、PCB、网表(.enet)、IO 分配表
  datasheets/    DDR3L / USB3320C / RTL8211E 规格书
  bringup/       以太网、SD、HDMI 720p+IO、Flash 自启动 的实测记录
vivado/          块设计 + 自写 HDMI TX RTL + 约束 + 构建 Tcl + 已生成 bit/xsa
vitis/           裸机自检程序（含 SD/USB/以太网/HDMI/bank34 IO 控制台）
linux/           EDF(Yocto) 层、设备树、镜像与 boot.bin 构建脚本、桌面说明
tools/           boot.bin 打包(bif)、JTAG 加载/烧写脚本
```

## 构建

> 脚本里保留了我本机的绝对路径（`C:/AMDDesignTools/2026.1/...`、`/mnt/c/...`），
> 换机器时需要按注释改路径。

### 1. 硬件工程（Vivado 2026.1）

```bash
cd vivado
vivado -mode batch -source build_project.tcl     # BD + 综合 + 实现 + bit + xsa
```

产出 `design_1_wrapper.bit` 与 `zynqmini_fb.xsa`（含 720p framebuffer 扫描逻辑）。

### 2. 裸机自检程序（Vitis 2026.1）

先用 XSA 建 platform，再编 `demo_app`。仓库里附了不依赖 CMake 的重建脚本：

```bash
bash vitis/build_demo.sh        # 输出 build/demo_app.elf
```

`demo_app` 提供串口自检菜单：SD 卡、USB(PHY+端口)、以太网(ping/TCP)、
EMIO latch、bank34 IO 控制台（`i` 进入，可设高/低、PWM 频率与占空比）。

### 3. Linux 镜像（EDF / Yocto，WSL Ubuntu 22.04）

```bash
# 首次：repo sync + gen-machine-conf + 层同步
bash linux/edf_regen_all.sh

# 改动设备树 / 层内容后
bash linux/edf_apply_overrides.sh        # 板级 overrides 进 layer
bash linux/build_edf_image.sh            # bitbake edf-linux-disk-image

# 导出 SDK 生成的 FSBL/DT -> boot.bin（含 bitstream）
bash linux/edf_sdtgen_fb.sh
bash linux/edf_bootbin_with_bit.sh
```

镜像产物：`build/tmp/deploy/images/zynqmini/*.wic.xz`。
写卡（Windows 下需要管理员 + `FILE_FLAG_NO_BUFFERING`，否则拒绝访问）：

```powershell
# 见 scratch/write_sd2.ps1 的做法：diskpart clean -> 裸写 -> 回读校验
```

### 4. 纯裸机 boot.bin（不含 Linux）

```bash
bash tools/make_bootbin.sh      # FSBL + bit + app.elf -> BOOT.bin
```

## 已验证状态（实测）

| 功能 | 结果 |
|---|---|
| SD 卡启动 Linux | BootROM → U-Boot → kernel 6.18 → systemd，`mmc0: new high speed SDHC card` |
| HDMI 720p 桌面 | `simple-framebuffer fb0` + IceWM + xterm，帧缓冲非零校验通过 |
| 以太网 | PC 直连 ping 0% 丢包（169.254.161.100，链路本地回退地址） |
| USB 主机 | 键盘正常；某款 2.4G 接收器在 Linux 下无 HID 上报（见下） |
| PS 性能 | ARM 866.67 MHz（`BogoMIPS 433.33`），DDR 533.33 MHz，CL7/tRCD7/tRP7 |
| DDR 稳定性 | `memtester 256M 1` 全项 `ok`，0 failure |
| QSPI 自启动 | `qspi-x4-single` 模式可脱机启动 |

## 已知问题

- **USB 无线接收器不工作**：`3554:F58E` Compx VXE 1K Dongle 在 Linux 下枚举正常
  （`hid-generic` 三接口、evdev 节点齐全）但**零 HID 上报**，同一颗接收器在 Windows 下正常；
  `usbhid.quirks=0x3554:0xF58E:0x440` 无效。换有线鼠标即可。详见 `linux/DESKTOP_WORKING.md`。
- X 服务器默认屏保会在空闲 10 分钟后把 framebuffer 涂黑，已用 `-s 0 -dpms` 关闭。
- PS DDR PHY 上限 534 MHz，DDR3-1333 不可达；ARM 可到 866 MHz。

## 参考

- AMD EDF：用 Yocto 替代 PetaLinux（2026.2 起 PetaLinux 弃用）
- SDHCI 初始化对照 U-Boot `drivers/mmc/zynq_sdhci.c`
- ULPI 视口时序对照 U-Boot `drivers/usb/ulpi/ulpi-viewport.c`
- TXS02612 电平转换：CMD/DAT 上不应再加外部上拉（Trenz Wiki）

## 致谢与许可

- **硬件设计**：立创开源硬件平台（OSHWHub）用户 **yydsdx** 的开源项目 **`zynq_mini_pi_S`** ——
  原理图、PCB、IO 定义均出自该项目，版权归原作者。**原项目已下架**（公开搜索不可得），
  同源可访问项目：[abuzzharobr9999 / zynq7-pi](https://oshwhub.com/abuzzharobr9999/zynq7-pi)。
  `docs/hardware/` 下文件仅作学习副本，转载/商用请遵循原项目授权并注明原作者。
- **器件规格书**：DDR3L / USB3320C / RTL8211E 手册版权归 Micron、Microchip、Realtek 各自所有，
  此处仅为方便查阅而收录。
- **软件部分**（Vivado 工程、自写 HDMI TX RTL、Vitis 自检程序、EDF 层与脚本、文档）：
  由 **Hermes Agent**（Nous Research，模型 **deepseek-flash**）在板卡所有者指导下完成，
  仅作学习参考，不提供任何担保。

