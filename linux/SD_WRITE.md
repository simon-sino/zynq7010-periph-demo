# SD 卡烧写（zqnmini Linux 桌面镜像）

产物（构建机 WSL `zynq`）：

```
~/edf/build/tmp/deploy/images/zynqmini/
    boot.bin                              # FSBL + bitstream(fb_scanout) + u-boot
    edf-linux-disk-image-*.rootfs.wic     # 分区1 esp(vfat,含 boot.bin/uImage/dtb)
                                          # 分区2 storage(vfat)  分区3 root(ext4)
    edf-linux-disk-image-*.rootfs.wic.xz  # 压缩版，写卡用这个
```

## 方式 A：Windows 上写（最简单）

1. 从 WSL 拷出来：

```bash
cp ~/edf/build/tmp/deploy/images/zynqmini/edf-linux-disk-image-*.rootfs.wic.xz \
   /mnt/c/Users/Simon/Documents/Zynq/
```

2. Windows 端用 **Win32DiskImager** 或 **balenaEtcher** 直接写 `.wic.xz`
   （Etcher 支持 xz；Win32DiskImager 只能写解压后的 `.wic`）。

   若用 Win32DiskImager：先解压
   ```powershell
   # PowerShell
   tar -xf .\edf-linux-disk-image-....wic.xz    # Win10+ 自带 bsdtar 支持 xz
   ```

3. 选**物理磁盘**（不是盘符），写入。

## 方式 B：WSL 里 dd

WSL2 默认看不到 SD 读卡器。两种办法：

- **usbipd-win**（管理员 PowerShell）：
  ```
  usbipd list
  usbipd bind   --busid <busid>
  usbipd attach --wsl --busid <busid>
  ```
  然后 WSL 里出现 `/dev/sdX`。
- 或直接把卡挂到 Windows（读卡器在 Windows 上），WSL 里用
  `sudo dd if=... of=/dev/sdX bs=4M conv=fsync status=progress`——**注意：绝不能写错盘**，
  先 `lsblk -o NAME,SIZE,MODEL` 确认。

```bash
xz -dc edf-linux-disk-image-*.rootfs.wic.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
sync
```

## 烧完检查（不用上板）

```bash
# WSL 里，卡插好后
lsblk
sudo mount /dev/sdX1 /mnt   # 分区 1 = esp
ls /mnt                     # 应看到 boot.bin / uImage / cortexa9-linux.dtb
sudo umount /mnt
```

`boot.bin` 应当在 **1.2 MB 以上**（FSBL + 2 MB bitstream 压缩后 + u-boot）。

## 上板启动

1. **SW1 拨到 SD 启动**（拨码后必须断电重上，`BOOT_MODE` 是上电锁存的）
2. 串口 COM3 @115200
3. 期望输出：

```
U-Boot 2026.01 ... 
Model: Zynq mini (xc7z010clg400-1)
...
[    0.000000] Kernel command line: earlyprintk console=ttyPS1,115200 root=LABEL=root rw rootwait
[    0.xxx] simple-framebuffer 1e000000.framebuffer: framebuffer at 0x1e000000, 1280x720, 5120 bytes/line
...
amd-edf login:
```

**HDMI 一上电就应该有输出**（PL 由 FSBL 装载后立即扫描 0x1E000000，起初是全黑/雪花，
Linux 起来后是控制台文字）。

## 进桌面

```bash
login: amd-edf        # 首次登录会要求改密码
startx /usr/bin/mini-desktop-session
```

应出现 twm 窗口管理器 + 一个 xterm（`mini-desktop-session` 是独立脚本；
我们没有覆盖 `xinit` 自带的 `/etc/X11/xinit/xinitrc`，否则 do_rootfs 会报文件冲突）。检查点：

```bash
cat /proc/fb                     # 0 simple
fbset                            # mode "1280x720-60", 32 bpp
dmesg | grep -i simple-framebuffer
xrandr                           # 只有一个 1280x720 模式

# 以太网 / SD / USB 同 TEST_PLAN.md
```

## 排错

| 现象 | 原因/处理 |
|---|---|
| HDMI 全黑、无信号 | `hdmi_5v_en`(F17) 没拉高 / bitstream 没进 boot.bin（看 boot.bin 大小） |
| 有信号但花屏/噪点 | WHS 只有 0.062 ns，可能采样边界；下一步加一级流水再压 |
| 画面左右偏移 2 像素 | fb_scanout 的 BRAM 读延迟补偿（预期行为，无害） |
| `startx` 报 no screens | `dmesg | grep fb0`；确认 `/dev/fb0` 存在，或 `modprobe simplefb` |
| 内核没打印 framebuffer 行 | DT 里 `chosen/framebuffer` 没进 dtb → 检查 `sdtgen -user_dts` 与 `simplfb.cfg` 是否生效（`zcat /proc/config.gz | grep FB_SIMPLE`） |
