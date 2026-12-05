# zynq_mini Linux 桌面（HDMI framebuffer）交付说明

## 产物（已拷到 Windows）

```
C:\Users\Simon\Documents\Zynq\
    edf-linux-disk-image-desktop.wic.xz    86 MB   ← 写 SD 卡用这个
    boot-fb-desktop.bin                    3.2 MB   ← 同内容的 boot.bin（备用）
```

wic 内部分区（`fdisk -l` 实测）：

| # | 起始扇区 | 大小 | 类型 | 内容 |
|---|---|---|---|---|
| 1 | 8 | 1 GB | FAT32 (`esp`) | `boot.bin` (3,324,224 B)、`boot.scr` |
| 2 | 2097160 | 2 GB | FAT32 (`storage`) | 空 |
| 3 | 6291464 | 739 MB | ext4 (`root`) | rootfs，含 `/boot/uImage` (5.9 MB) |

## 启动链（从 wic 里实测出来的，不是推测）

```
FSBL  ← boot.bin 第 1 段
  ├─ 装载 PL:  download-zynqmini.bit  (HDMI 扫描器立刻开始跑)
  └─ u-boot ← boot.bin 第 3 段（内含控制 FDT）
       └─ boot.scr:
            ext4load mmc 0:3 ${kernel_addr_r} /boot/uImage     ← 内核在 ext4 分区
            fdt get value bootargs /chosen bootargs            ← 从 u-boot 的控制 FDT 取
            setenv bootargs ${bootargs} root=PARTUUID=... ro rootwait
            bootm ${kernel_addr_r} - ${fdtcontroladdr}          ← 内核吃的就是这份 FDT
```

**关键点：内核的设备树 = u-boot 的控制 FDT**，不是分区里的 dtb 文件。所以
`simple-framebuffer` 和 `console=ttyPS1` 都必须写进那份 DT。

## 已验证的证据

u-boot 控制 FDT（`u-boot-zynqmini-2026.01-*.dtb`，30,976 B，21:00）：

```
chosen {
    stdout-path = "serial0:115200n8";
    bootargs = "earlyprintk console=ttyPS1,115200";
    framebuffer@1E000000 {
        compatible = "simple-framebuffer";
        reg    = <0x1e000000 0x800000>;   /* 8 MB @ 0x1E000000 */
        width  = <0x500>;                 /* 1280 */
        height = <0x2d0>;                 /* 720  */
        stride = <0x1400>;                /* 5120 = 1280*4 */
        format = "x8r8g8b8";
        status = "okay";
    };
};
reserved-memory: 2 个条目（含 no-map 的 fb 区域）
usb-nop-xceiv / rgmii-id / broken-cd: 都在
```

分区 1（`mdir` 实测）：`boot.bin` 3,324,224 B + `boot.scr` 1,126 B。
`boot.bin` 的 BIF：`fsbl.elf` → `download-zynqmini.bit` → `u-boot.elf` → `cortexa9-linux.dtb`。

## 硬件侧（HDMI 出图）

| 项 | 值 |
|---|---|
| 分辨率 | 1280×720@60（像素 73.75 MHz / 串行 368.75 MHz，50 MHz 晶振 PLL M=59 D=2） |
| 帧缓冲 | DDR `0x1E000000`，1280×720×32bpp，stride 5120，`x8r8g8b8` |
| PL 逻辑 | `fb_scanout`（AXI HP0 读 + 双行乒乓 BRAM）→ `rgb2tmds`（OSERDESE2） |
| 时序 | **WNS +3.500 ns / WHS +0.062 ns** |
| bitstream | 2,083,948 B，已打进 boot.bin |
| 为什么不用官方 IP | xc7z010clg400-1(-1) 上 `v_hdmi_txss1`/`v_hdmi_tx_ss`/`v_hdmi_tx`/`v_hdmi_tx1` **全部 NOSUPPORT**；6.x 内核又删了老的 `drivers/gpu/drm/xilinx/` |

## 用户态

`DISTRO_FEATURES += x11`；装了 `xserver-xorg`、`xf86-video-fbdev`、`xinit`、`xauth`、`xterm`、
`twm`、`font-misc-misc`，以及 `mini-desktop`（提供 `/usr/bin/mini-desktop-session`）。
Zynq-7010 无 GPU，全部软件渲染。

### 网络（`zynqmini-net` recipe，实测已进 rootfs）

EDF 镜像默认启用 `systemd-networkd` 但**不给任何 `.network` 文件**，eth0 会没有任何 IP；`openssh`
装了却没启用 sshd。已补：

```
/etc/systemd/network/10-eth0.network
    [Match] Name=eth0
    [Network] DHCP=yes
              Address=169.254.161.100/16      ← 直连 PC 也能通（沿用裸机调试地址）
/etc/systemd/system/multi-user.target.wants/sshd.service -> /lib/systemd/system/sshd.service
```

登录用户：`root`（密码锁定）、**`amd-edf`（uid 1000，密码为空，直接回车）**。

## 镜像内容速查（1094 个包，rootfs 355 MB）

| 类别 | 实测内容 |
|---|---|
| 内核 | `6.18.10-xilinx-g4f7afe14f724`，macb/sdhci/chipidea+ulpi/qspi/gpio **全部内建**，只有 USB gadget 是模块 |
| init | `systemd 255.21` |
| 桌面 | `xserver-xorg` + `xf86-video-fbdev` + `xinit` + `xauth` + `xterm` + `twm` + `font-misc-misc` + `mini-desktop` |
| 网络 | `iproute2 6.7`、`iptables 1.8.10`、`ethtool 6.7`、`openssh`(sshd 已启用)、`systemd-networkd` |
| 工具 | `bash 5.2.21`、`packagegroup-core-full-cmdline`（coreutils/findutils/grep/sed/tar…） |
| 无 | Python、Perl、GPU 驱动 |


## 上板步骤

### SD 卡实际布局（32 GB 卡，已写 + 已扩分区）

```
p1  offset 4096        1.0 GiB   FAT32  label=esp      boot.bin / boot.scr      (Windows: D:)
p2  offset 1 GiB       2.0 GiB   FAT32  label=storage  (Windows: E:)
p3  offset 3 GiB      25.9 GiB   ext4   label=root     rootfs
```

镜像本身只有 3.8 GB（wic 里 p1/p2 是固定大小），写进 32 GB 卡后剩余空间已通过改写 MBR
把 p3 扩到 25.9 GiB。首次启动时 `systemd-growfs-root.service` 会用 `resize2fs`
把 ext4 文件系统扩满该分区（`e2fsprogs-resize2fs` 已加入镜像）。
若没自动扩，板上执行：`resize2fs /dev/mmcblk0p3`（`sfdisk`/`parted`/`fdisk` 也都在镜像里）。
MBR 原始备份：`C:\Users\Simon\Documents\Zynq\sdcard_mbr_backup.bin`。


1. 写卡：`linux/SD_WRITE.md`（Etcher 直接吃 `.wic.xz`，或 WSL `dd`）
2. SW1 拨到 **SD 启动**，**断电重上**（`BOOT_MODE` 上电锁存）
3. 串口 COM3 @115200，期望：
   ```
   U-Boot 2026.01 ...
   [    0.000000] Kernel command line: earlyprintk console=ttyPS1,115200 root=PARTUUID=... ro rootwait
   [    x.xxx] simple-framebuffer 1e000000.framebuffer: framebuffer at 0x1e000000, 1280x720, 5120 bytes/line
   amd-edf login:
   ```
4. 登录后：`startx /usr/bin/mini-desktop-session` → twm + xterm

> 默认用户 `amd-edf`（EDF 镜像的 reference 用户，首登会要求改密码）。若登录失败，
> 用 u-boot 的 `setenv bootargs ... init=/bin/sh` 查出用户，或直接把 rootfs 里
> `/etc/shadow` 清空 root 密码。

## 已知限制

- **WHS 仅 +0.062 ns**：画面若有偶发噪点，是 PL 采样边界，加一级流水即可。
- 图像会**右移约 2 像素**（BRAM 读延迟 + 32bit 半字选择，设计取舍，桌面无感）。
- USB 仍未通（ULPI 视图口读不到 PHY，怀疑板上 `X4` 24 MHz 晶振/`U18` 1.8 V，需示波器）。
- 无 GPU：X 是软件渲染，别指望动画流畅。
