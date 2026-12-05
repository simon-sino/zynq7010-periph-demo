# Linux 桌面（HDMI）— 上板验证通过的完整链条

记录 2026-11-01 的收官结论：**Zynq-7010 自建板通过 PL 直出 TMDS 驱动 1280×720 HDMI，
Linux 桌面（twm + xterm）自动启动并显示**。本文替代早期 `DESKTOP.md` 的实验记录。

## 1. 数据通路

```
DDR 0x1E000000 (8 MB, simple-framebuffer)
      │  AXI HP0 读 (64-bit, 100 MHz)
      ▼
design_fb / fb_scanout ──行缓冲乒乓──► rgb2tmds ──OSERDESE2──► TMDS 3 数据对 + 时钟
      ▲ 像素时钟 73.75 MHz                    (H16/H17, D19/D20, C20/B20, B19/A20)
      │
   clock_gen (PLLE2: 50 MHz → 368.75 / 73.75 MHz)

内核 simplefb 写 DDR ── fbcon / X(fbdev) 读 /dev/fb0
```

- `boot.bin` = FSBL + `design_fb` bitstream + u-boot + dtb（FSBL 上电即配置 PL）
- 内核：`simple-framebuffer` @0x1E000000, 1280×720×32, stride 5120, `x8r8g8b8`
- X：`xf86-video-fbdev` + `twm` + `xterm`，`mini-desktop.service` 在 tty1 上 `startx`

## 2. 这次修掉的四个 bug（每一个都足以让屏幕全黑）

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| 1 | 显示器「无信号」 | `fb_hdmi.xdc` **从未被解析**（`add_files` 报 already exists → skipping），10 个端口全部自动分配引脚 | 构建脚本显式置 `is_enabled/used_in_synthesis/used_in_implementation = true` 并 `puts` 校验 |
| 2 | 修了 #1 仍无信号 | 像素域复位 `rst_sync <= rst_sync(0) & '1'`（常量）→ `pix_rst` 恒高，OSERDESE2 永不出复位 | 改为移入真实复位源 `rst_axi`（高有效，来自 `proc_sys_reset`） |
| 3 | WNS = **-4.62 ns** | `fb_scanout` 的"取行" toggle 握手是像素域↔AXI 域同步器 flop，未声明异步 | `set_clock_groups -asynchronous -group pllclk1 -group clk_fpga_0` → **WNS +3.118** |
| 4 | 桌面起不来，屏幕只剩 X 的日志文字 | `/var/log -> volatile/log`，而 `/var/volatile` 是开机为空的 tmpfs → 断链；X 第一件事写日志，失败即 `Fatal server error` 退出 | drop-in 里 `mkdir -p /var/volatile/log`（**不能写 `/var/log`**，悬空链接报 `File exists`）+ `/tmp/.X11-unix` 1777；另加 tmpfiles 规则 |

> #1 的副作用特别坑：引脚未约束时布局器随便摆，时序报告显示 **WNS +3.500"很好"**。
> 判断依据必须是实现日志里真的出现 `Parsing XDC File .../fb_hdmi.xdc`。

## 3. 关键约束与参数

```tcl
create_clock -period 20.000 [get_ports clk50]
# PLLE2: CLKIN_PERIOD=20.000 CLK_MULTIPLY=59 CLK_DIVIDE=2 CLKOUT0_DIV=4 CLKOUT1_DIV=20
#        → VCO 1475 MHz, serclk 368.75 MHz, pixclk 73.75 MHz
# 引脚（与已验证 hdmi_ref 一致）
clk_p/clk_n = H16/H17 ; data_p/n = D19/D20, C20/B20, B19/A20
IOSTANDARD TMDS_33 ; SLEW FAST ; hdmi_5v_en = F17 (TPS2051 EN，恒 1)
```

```dts
framebuffer@1E000000 {
    compatible = "simple-framebuffer";
    reg = <0x1E000000 0x00800000>;   /* 8 MB，与 reserved-memory 一致 */
    width = <1280>; height = <720>;
    stride = <5120>;                 /* 1280 * 4 */
    format = "x8r8g8b8";
};
```

## 4. 串口与登录

- `earlycon console=ttyPS0,115200` —— **是 ttyPS0**：DT 别名 `serial0` → `serial@e0001000`，
  xuartps 按别名编号；写 `ttyPS1` 会完全静默（内核在跑但一句日志都看不到）
- root 空密码（`usermod -p '' root`，仅开发板）
- 自检：`cat /proc/cmdline`、`ls -l /dev/fb0`、`tail -40 /var/log/Xorg.0.log`

## 5. 桌面单元与 xterm 网格

```ini
ExecStart=/usr/bin/startx /usr/bin/mini-desktop-session -- vt1
TTYPath=/dev/tty1 ; StandardInput=tty ; Restart=on-failure
After=... systemd-tmpfiles-setup.service ; Wants=systemd-tmpfiles-setup.service
```

```sh
twm &
exec xterm -geometry 160x45+0+0 -bg black -fg white -fn fixed
```

160×45 对应 1280×720 / 8×16 字符网格；用 6×13 字体时字符网格与屏幕宽度不符，长行会在错误位置折行。

## 6. 不拔卡/不重打镜像的更新方式（已实测）

| 改动类型 | 手段 | 实测 |
|---|---|---|
| PL（bitstream / `boot.bin`） | JTAG 灌 DDR → U-Boot `fatwrite mmc 0:1 0x08000000 boot.bin <size>` | 3,324,220 B，写入 413 ms（7.7 MiB/s） |
| rootfs（配置/脚本） | `init=/bin/sh` 进 root shell 直接改，`sync` 固化 | 已用此方式修好 `/var/log`、xterm 网格 |
| 完整镜像 | `bitbake edf-linux-disk-image` + 写卡 | 4 GB，约 2.5 min @27 MB/s |

## 7. 顺带确认

- **USB 主机可用**：Linux 下 `ci_hdrc` 枚举到 USB 无线鼠标（`CX HP FM530a MS 2.4G`，`hid-generic`），
  `/dev/input/event0..3` 齐全 —— 裸机阶段验证的 ULPI 通路在 Linux 下同样成立
- SD：CMD 3.3V 侧虚焊修复后，BootROM → U-Boot → 内核 → rootfs 全链路通
- 无害噪声：`iwd`/`wpa_supplicant` 无硬件仍重试，已在构建层 mask

## 8. 网络与输入（v3 镜像现场验证）

- **网卡被重命名为 `end0`**：`10-eth0.network` 里写 `[Match] Name=eth0` 永远匹配不上，
  板子拿不到任何 IPv4。改成 `Name=e*`（`OriginalName=` 不是所有 systemd 版本都支持）。
  生效后与 PC 直连网线可 ping 通（PC 侧 APIPA 自动落 169.254.161.220/16）。
- **鼠标"有指针但不动"**：分两层，都实测过。
  1. *X 侧*：设备热插拔后被重新枚举，新的 `event*` 节点换了路径，libinput 按"设备同名"去重，
     日志表现为 `No input driver specified, ignoring this device` +
     `This device may have been added with another device file`，真指针节点被跳过。
     干净上电（设备在 X 启动前就插好）可避免；热插拔后需 `systemctl restart mini-desktop`。
  2. *设备侧*：**这颗 `3554:F58E` Compx VXE 1K Dongle 在 Linux 下完全不产生 HID 报告**
     （Windows 下正常）。45 秒内 `event0..event6` 全部 0 字节，而枚举、`hid-generic`
     三接口绑定、evdev 节点（`rel=1943`）、供电（`ctrl=on/active`）全部正常；
     `usbhid.quirks=0x3554:0xF58E:0x440`（MULTI_INPUT|ALWAYS_POLL）通过 U-Boot
     `fdt set /chosen bootargs` 注入并确认进了 `/proc/cmdline`，仍然 0 字节。
     → 结论：dongle 与 Linux usbhid 不兼容（疑似需要厂商初始化才开 RF 上报），换有线鼠标/换品牌。
- **改 bootargs 的正确姿势**：`boot.scr` 里是 `fdt get value bootargs /chosen bootargs`
  再 `setenv bootargs ${bootargs} root=PARTUUID=...`，所以 U-Boot 环境变量会被覆盖，
  必须在 **DT 的 `/chosen/bootargs`** 上改（或启动前 `fdt set` 后 `boot`）。
- X 进程若退出（`ps` 里只剩孤儿 `xterm`/`icewm`），HDMI 表现为**有信号但全黑**；
  判据是 `ps ax | grep Xorg` 无结果，`systemctl restart mini-desktop` 即可恢复。

## 9. 仍未做

- 桌面仅 IceWM+xterm 最小验证，未做窗口应用/中文字体等
- PS 性能现场确认：`-3` 硅片 / ARM 866 MHz / DDR 533 MHz,CL=7 见 `PS_PERF_PLAN.md`
