# HDMI 720p 核 + bank34 IO 控制台（flash 验证程序）

记录 2026-10-26 这次对裸机验证程序的两处改造，以及它和 Linux 桌面镜像共用同一套
HDMI 核的关系。

## 1. 为什么换掉旧的 HDMI 模块

`design_1` 里原来的 `hdmi_tx_top`（Verilog，1024×768@60）在板上从来没有出过图：
显示器报"无信号"，即连 TMDS 时钟都没有。用 JTAG 把已验证的 720p bitstream 装进
PL 立刻出彩条，证明引脚/5V/显示器全部正常 → 问题在该模块自身：

- MMCM 输出没有显式 `BUFG`（依赖 Vivado 自动插入）
- `proc_sys_reset_65m/325m` 依赖 `build_project.tcl` "约定"生成，实际未验证
- 整个模块从未在硬件上验证过

所以直接替换，而不是继续调试它。

## 2. 新的 `hdmi720_top`（同接口替换）

端口与旧模块完全一致，BD 里只换 cell，`axi_gpio_1/gpio_io_o → pattern[3:0]`
的连线和板级约束都不用改：

| 端口 | 方向 | 说明 |
|---|---|---|
| `clk_50m` | in | K17 板上 50 MHz 晶振 |
| `rst_n` | in | PS `FCLK_RESET0_N`，像素域内被拉长 256 拍 |
| `pattern[3:0]` | in | AXI GPIO1，选图案 |
| `tmds_clk_p/n`, `tmds_d0..d2_p/n` | out | TMDS_33，39 Ω 串阻 |
| `hdmi_5v_en` | out | F17 → TPS2051 EN，恒 1 |

内部结构（全部为已验证的 VHDL 核）：

```
clk_50m ── clock_gen (PLLE2: M=59, D=2 → VCO 1475 MHz)
             ├─ CLKOUT0 /4  = 368.75 MHz  串行时钟 (serclk)
             └─ CLKOUT1 /20 =  73.75 MHz  像素时钟 (pixclk)
pixclk ── timing_generator("HD720P")  → hsync/vsync/video_active/pixel_x/pixel_y
pixclk ── pattern_gen_sel(pattern)    → rgb[23:0]
pixclk+serclk ── rgb2tmds → tmds_encoder ×3 → serializer(OSERDESE2 10:1)
```

### pattern_gen_sel：7 种图案

`pattern[3:0]`（串口菜单 `4` 号测试项打印的名字与实际图案现在一致）：

| 值 | 图案 |
|---|---|
| 0 | SMPTE 彩条（8 条，每条 160 px） |
| 1 | 横向渐变 `R=G=x/5, B=255-R` |
| 2 | 纵向渐变 |
| 3 | 64 px 棋盘 |
| 4 | 彩色循环（每帧换色） |
| 5 | 对角渐变 |
| 6 | 全白 |

实现要点（这些是被时序逼出来的）：

- **两级流水**：第一级寄存 `px*51`、`py*91`、`(px+py)*51`、bar 译码、棋盘位；
  第二级选图案并寄存输出。全部挤在一拍里时（DSP48 + 6 级 LUT）在 13.56 ns
  周期里差 1.6 ns。
- `(px+py)*51` 是 17×17 位乘法，结果寄存器必须 **34 位**（写 32 位会报
  `Synth 8-690`）。
- `video_active` 同步延迟两级，保证消隐窗口和像素对齐（整幅图右移 2 px，无影响）。
- `pattern` 来自 PS 时钟域（`clk_fpga_0` 100 MHz），在像素域用**两级触发器**同步，
  XDC 里对 `clk_fpga_0 ↔ pllclk*` 声明 `set_false_path`。不声明时 24 条违例路径
  全部落在 `axi_gpio_1 → rgb_reg`。

### 结果

- `design_1` 综合/实现/bitgen 通过：**WNS +0.005 ns, WHS +0.043 ns**（余量很薄，
  时序是"刚好过"）
- `BOOT.bin` = FSBL + `design_1_wrapper.bit` + `demo_app.elf` = 2,373,368 B

## 3. bank34 IO 控制台（串口）

板子 bank34 lane 8–24 的 P/N 在 IO 分配表里标 NC（没接任何器件），共 17 对 = 34 位，
正好是 PS 的 `EMIO[33:0]`：**偶数位 = lane 的 P，奇数位 = lane 的 N**。

串口菜单按 `i` 进入，命令逐行输入（带回显）：

```
s <bit> <0|1>        静态电平，bit 0..33
w <bit> <hz> <duty>  PWM，1..50000 Hz，占空比 1..99 %
f <bit> <hz>         固定 50 % 占空比
x <bit>              停止 PWM 并拉低
a / l / q            全低 / 列表 / 退出
```

PWM 是**软件生成**：ARM 全局定时器做 1 µs 时基，`io_service()` 在菜单空闲循环和
IO 控制台的行读取里被调用。因此：

- 分辨率 1 µs，抖动几 µs，上限约 50 kHz
- 跑其它阻塞测试时脉冲会停（预期行为，文档化）
- 全局定时器计数率按 CPU 666.67 MHz 的一半写死（`IO_COUNTS_PER_US 333`），
  因为 BSP 的 `COUNTS_PER_SECOND` 指向本头文件集合里没有定义的
  `XPAR_CPU_CORTEXA9_0_CPU_CLK_FREQ_HZ`

## 4. 与 Linux 桌面镜像的关系：同一个核，只换像素源

Linux 那份 bitstream（`design_fb`）用的是**完全相同**的 `clock_gen` /
`timing_generator("HD720P")` / `rgb2tmds` / `serializer`，参数一字不差
（M=59、D=2、CLKOUT0_DIV=4、CLKOUT1_DIV=20 → 368.75 / 73.75 MHz）。差别只在
像素从哪来：

| | 裸机验证程序 (`design_1`) | Linux 桌面 (`design_fb`) |
|---|---|---|
| 像素源 | `pattern_gen_sel`（AXI GPIO 选 7 种图案） | `fb_scanout`（从 DDR `0x1E000000` 取帧） |
| 数据通路 | 无 DDR 访问 | AXI HP0 → 行缓冲双行乒乓 → TMDS |
| 分辨率/时序 | 1280×720@60 | 1280×720@60（同 CEA-861） |
| 软件接口 | 串口菜单 | `/dev/fb0`（`simple-framebuffer`） |

`simple-framebuffer` 节点参数必须和 `fb_scanout` 对齐：
`reg = <0x1E000000 0x800000>`、`width = 1280`、`height = 720`、
`stride = 5120`、`format = "x8r8g8b8"`。

所以"合入 Linux"不是再写一份 HDMI，而是：**一套 HDMI 核两个像素源**。
裸机镜像在这里的作用是分层诊断——如果 Linux 起不来但裸机镜像能出彩条，
问题一定在内核/驱动/帧缓冲侧，不在 PL 或 TMDS 链路上。

## 5. 构建脚本

| 脚本 | 作用 |
|---|---|
| `vivado/swap_hdmi720.tcl` | 把 BD 里的 `hdmi_tx_top` 换成 `hdmi720_top`（一次性） |
| `vivado/hdmi720_build3.tcl` | 重跑 module-ref 的 **OOC 综合** + `synth_1` + `impl_1` |
| `vitis/build_demo.sh` | 手工编译/链接 `demo_app.elf`（不依赖 CMake/ninja 生成树） |
| `tools/make_bootbin.sh demo` | 打 `BOOT.bin` |

**坑**：`design_1` 里 `hdmi720_0` 是 module reference，有独立的 OOC 综合 run
（`design_1_hdmi720_0_0_synth_1`）。改了 VHDL 只 reset `synth_1` 是没用的——
OOC 网表还是旧的，两轮构建会给出**一模一样**的失败路径。必须显式
`reset_run design_1_hdmi720_0_0_synth_1`。

**另一个坑**：`board.xdc` 曾被一个写错的 Tcl 补丁步骤截断成 0 字节（
`open ... w` 后 `puts` 报错）。现在按 `板子IO分配.xlsx` + 已验证 HDMI 引脚表重建，
EMIO 的 34 条约束是逐条写死的——XDC 里 `foreach` + `{gpio_emio[$bit]}` 不会展开，
34 个脚会全部漏掉。
