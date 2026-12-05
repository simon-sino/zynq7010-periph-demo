# Zynq mini → AMD EDF (Yocto) 构建实录（实测版）

> 取代 `EDF_FLOW.md`（那份是基于教程原文的草案，sdtgen 用法和分区号都是猜的）。

来源：AMD *Custom Zynq 7000 Board EDF Tutorial*（`edf.docs.amd.com`），release **`amd-edf-rel-v26.06.1`**
（配套 Vivado/Vitis 2026.1）。PetaLinux 已被 EDF 取代（UG1144：2026.2 弃用），EDF 是开源 Yocto 层，
**不需要 AMD 账号**，所以本机 `www.amd.com` 不可达不影响构建。

## 0. 环境（WSL2 `zynq`, Ubuntu 22.04）

```bash
repo init -u https://github.com/Xilinx/yocto-manifests.git \
          -b refs/tags/amd-edf-rel-v26.06.1 -m default-edf.xml
repo sync -j8               # 1.1 GB, 18 layers
source edf-init-build-env   # 注意：会 chdir 到 ~/edf/build
```

踩过的坑（不修 bitbake 起不来）：

| 症状 | 修法 |
|---|---|
| `locale.Error: en_US.UTF-8` | `apt install locales language-pack-en-base && locale-gen en_US.UTF-8` |
| `HOSTTOOLS 缺 lz4c pzstd unzstd zstd` | `apt install zstd liblz4-tool` |
| `bitbake: command not found` | 别用 `source ... \| tail`（管道=子 shell），用 `> log 2>&1` |
| 脚本里相对路径全错 | `edf-init-build-env` 后 PWD=`~/edf/build`，脚本一律绝对路径 |

## 1. XSA → SDT（`sdtgen`）

`sdtgen` 是 **Vitis 自带工具**（教程里 `source settings64.sh` 就是为它）。用 Windows 版，非交互一行搞定
（`-` 开头参数会被包装成 `set_dt_param ...; generate_sdt`）：

```bash
Vitis/bin/sdtgen.bat -xsa vivado/zynqmini.xsa \
                     -dir linux/sdt \
                     -user_dts linux/dts/zynqmini.dtsi
```

产物：`pcw.dtsi`、`pl.dtsi`、`zynq-7000.dtsi`、`system-top.dts`、`ps7_init*`、`zynqmini.bit`。

坑：
- **overlay 不能放在 `-dir` 目录内**（sdtgen 要 copy 它进去 → 源=目标 → `permission denied`）。
- **overlay 里不能写 `#include <dt-bindings/...>`**：gen-machine-conf 的 lopper 用
  `cpp -nostdinc -I include`（相对 `build/`）预处理，宏解析不到 → 用数值（`GPIO_ACTIVE_LOW == 1`）。

验证 overlay 生效：`grep -n zynqmini sdt/system-top.dts` → `#include "zynqmini.dtsi"`。

## 2. machine conf

```bash
bitbake-layers create-layer "$HOME/edf/build/sources/meta-zynqmini"
gen-machine-conf parse-sdt --hw-description hw_project_sdt \
      -c "$HOME/edf/build/sources/meta-zynqmini/conf" \
      --machine-name zynqmini -g full
bitbake-layers add-layer "$HOME/edf/build/sources/meta-zynqmini"
```

坑：`--hw-description` **必须是 build 目录内的相对路径**。传 `/mnt/c/...` 会让它 copy 成
`build/hw-description/zynqmini/mnt/c/...` 嵌套目录，lopper 的 include 路径全错。

生成的 `zynqmini.conf` 关键项（自动推出，都对）：

```
BBMULTICONFIG += "zynqmini-cortexa9-fsbl"                 # FSBL 走 multiconfig
FSBL_MCDEPENDS = "mc::zynqmini-cortexa9-fsbl:fsbl-firmware:do_deploy"
XILINX_WITH_ESW = "sdt"
SYSTEM_DTFILE = "${SYSTEM_DTFILE_DIR}/system-top.dts"     # 内核 DT = 我们这份 SDT
CONFIG_DTFILE = conf/dts/zynqmini/cortexa9-linux.dts
DEFAULT_HW_BOOT_MODE = "5"                                # SD 启动
MACHINE_FEATURES += "fpga-overlay"                        # 另有 usbhost/ext2/vfat...
IMAGE_BOOT_FILES =+ "devicetree/<dtb>"
```

**必须覆盖的两项**（gen-machine-conf 猜不出来）→ `linux/edf_layer/zynqmini-board.inc`，
由 `edf_apply_overrides.sh` 装进 layer 并在 machine conf 末尾 `require`：

```
SERIAL_CONSOLES = "115200;ttyPS1"       # 控制台是 UART1，不是 UART0
KERNEL_BOOTARGS:zynq = "earlyprintk console=ttyPS1,115200 root=LABEL=root rw rootwait"
```

`root=` 不能用上游默认 `/dev/mmcblk0p2`：`edf-disk-single-rootfs.wks` 是
**1=esp/vfat（启动文件）、2=storage/vfat、3=root/ext4**，rootfs 在 p3。

## 3. 产物

```bash
MACHINE=zynqmini bitbake xilinx-bootbin          # FSBL + bitstream + u-boot + dtb
MACHINE=zynqmini bitbake edf-linux-disk-image    # wic: esp(1G vfat)+storage(2G)+root(ext4)
```

教程里用 SoC 级 machine 建 wic 再手工 `wic cp boot.bin <wic>:1`；用**板级** machine 时
`IMAGE_BOOT_FILES` 已含 `boot.bin`，会自动进分区 1，无需手工 cp。

写 SD：

```bash
xz -dc edf-linux-disk-image-*.wic.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

## 4. 设备树事实（与硬件一一对应）

| 项 | 值 | 来源 |
|---|---|---|
| 以太网 | `gem0`, `phy-mode="rgmii-id"`, RTL8211E @ MDIO 0 | pcw.dtsi 自动 + overlay 补 `phy-handle`/`mdio` |
| USB | `usb0` ULPI + `usb-nop-xceiv`，复位 MIO46（`&gpio0 46 1`） | pcw.dtsi 给 `usb-reset`，overlay 给 phy 节点 |
| SD | `sdhci0` 4-bit，`broken-cd`（无 CD 脚）、`disable-wp` | overlay |
| 串口 | `uart1` → `ttyPS1` 115200 | pcw.dtsi + board.inc |
| QSPI | `qspi` 单 CS | pcw.dtsi |
| HDMI | 纯 PL 图案发生器，**无驱动**；bitstream 在 boot.bin 里由 FSBL 装载 | hdmi_ref 工程 |

内核 `xilinx_zynq_defconfig`（linux-xlnx 6.18.10）已含全部所需驱动，无需配置片段：
`MACB`（以太网）、`MMC_SDHCI_OF_ARASAN`（SD）、`USB_CHIPIDEA`+`_HOST`+`USB_ULPI`+`NOP_USB_XCEIV`（USB）、
`SPI_ZYNQ_QSPI`、`GPIO_ZYNQ`、`DRM`+`DRM_XLNX`（将来做 fb）、`FPGA_MGR_ZYNQ_FPGA`。

## 与 PetaLinux 的差异

| PetaLinux | EDF |
|---|---|
| `petalinux-create/-config/-build` 专有命令 | 标准 `bitbake` + layer |
| BSP 包 | meta-zynqmini layer（gen-machine-conf 生成） |
| `petalinux-package --boot` | `bitbake xilinx-bootbin` |
| rootfs 由 petalinux 定制 | Yocto image 配方（`IMAGE_INSTALL`） |
| 需 AMD 账号下载安装包 | 公开 git 仓库 |
