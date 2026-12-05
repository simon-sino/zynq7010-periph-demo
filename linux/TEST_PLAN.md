# 装好 SD 卡后的自检清单

前提：SD 卡已写入 `edf-linux-disk-image-*.wic`（分区 1 = esp/vfat 启动文件、2 = storage、3 = root）。
板上 SW1 拨到 **SD 启动**（`BOOT_MODE` 上电锁存，拨完必须断电重上），串口 COM3 @115200。

## 0. 串口看到什么算成功

```
U-Boot 2025.xx ... (FSBL 打印后)
Model: Zynq mini (xc7z010clg400-1)
...
[    0.000000] Booting Linux on physical CPU 0x0
[    0.000000] Kernel command line: earlyprintk console=ttyPS1,115200 root=LABEL=root rw rootwait
...
amd-edf login:
```

## 1. 根文件系统与串口

```bash
cat /proc/cmdline                 # 应含 console=ttyPS1,115200 root=LABEL=root
mount | grep ' / '                # /dev/mmcblk0p3 on / type ext4
ls /dev/mmcblk0*                  # p1 p2 p3 都在
```

## 2. 以太网（macb）

```bash
ip -br a                                                  # eth0 有地址（DHCP）或 link UP
ethtool eth0 | head -20                                   # Speed: 1000Mb/s Full
dmesg | grep -iE 'macb|phy|RTL8211'                       # PHY 识别 + link up
ping -c 3 <网关>
```

手工配地址（没有 DHCP 时）：

```bash
ip addr add 169.254.161.100/16 dev eth0 && ip link set eth0 up
```

## 3. SD

```bash
dmesg | grep -i mmc          # mmc0: SDHCI ... 4-bit
lsblk
```

## 4. USB（当前已知硬件疑点）

```bash
dmesg | grep -iE 'usb|ulpi|chipidea'
lsusb
```

如果 `dmesg` 里出现 `chipidea: probe failed` / 没有任何 `ci_hcd` 行，且 `lsusb` 空，
与 JTAG 下的实测一致（ULPI 视图口读不出 PHY 寄存器）。此时需要示波器量：
`X4` 24 MHz 是否起振、`U18` pin1（→ Zynq A11）是否 60 MHz、`U18` pin28/30/32 是否 1.8 V。

## 5. HDMI

纯 PL 图案发生器，无驱动：**Linux 启动过程中/启动后显示器应一直有图案**。
- 有图案 → PL 由 FSBL 装载成功（与 bare-metal 时一致）
- 无图案 → `boot.bin` 里 bitstream 段缺失，检查 `IMAGE_BOOT_FILES` / `xilinx-bootbin` 的 BIF

## 6. 其它

```bash
dmesg | grep -i fpga         # FPGA manager（后续可在 Linux 里重载 PL）
cat /proc/device-tree/model  # "Zynq mini (xc7z010clg400-1)"
ls /sys/class/gpio/          # MIO46 复位线（USB PHY）
```
