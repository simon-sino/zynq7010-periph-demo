# SD 卡（SD0）调试准备 — zynq_mini / xc7z010clg400-1

状态：**软件侧已就绪，等插入 microSD 卡后复跑即可**（2026-10-24 夜）

## 1. 硬件事实（来自 `Netlist_PCB_zynq_mini_2026-10-14.enet` + `板子IO分配.xlsx`）

| 项目 | 结论 |
|---|---|
| PS 端 | SD0，MIO40..45（bank1，**1.8V**）；MIO40=SCK（经 R44 33Ω 串阻），41=CMD，42..45=D0..D3 |
| 电平/复用 | U21 = **TXS02612RTWR**（SDIO 二选一 + 1.8V↔3.3V 电平转换） |
| 通道选择 | U21 第 24 脚 SEL 由 **R53 4.7k 下拉到 GND** → SEL=0 → 选中 **B0 端口** → CARD1 卡座 |
| 电平侧供电 | VCCA(pin5)=1V8（Zynq 侧），VCCB0(pin21)=3V3，VCCB1(pin17)=3V3（B1 端口未用，8/10/12/13/14/15 悬空） |
| 卡座 | CARD1 = TF-01A（Micro-SD），卡座 VDD 直接接 3V3，**常供电、无电源开关** |
| 卡检测 | **没有 CD 引脚**（TF-01A 9~13 脚悬空），W 也没有 WP → `XPAR_XSDPS_0_HAS_CD=0`、`HAS_WP=0` |
| 上拉 | 卡侧 CMD(R82)、DAT3(R54) 4.7k 上拉到 3V3；DAT0~2 仅靠 mux 内部 70k |

结论：**硬件连线正确，SEL 固定选中卡座**，PS 侧无需控制任何 GPIO。软件上不能依赖 CD/WP，
判断“卡在不在”只能靠 CMD 响应。

## 2. PS 配置（已确认写进 `vivado/ps_config.tcl` 并已生效）

```
PCW_EN_SDIO0                     = 1
PCW_SD0_PERIPHERAL_ENABLE        = 1
PCW_SD0_SD0_IO                   = MIO 40 .. 45
PCW_SDIO_PERIPHERAL_FREQMHZ      = 100      # SLCR 0xF8000150 = 0x00000A01
PCW_SD0_GRP_CD_ENABLE            = 0        # 无卡检测
PCW_SD0_GRP_WP_ENABLE            = 0
```
BSP 侧：`XPAR_XSDPS_0_BASEADDR=0xE0100000`、`XPAR_SDHCI0_SDIO_CLK_FREQ_HZ=100MHz`、
`XPAR_XSDPS_0_HAS_CD/HAS_WP=0`。

## 3. 已用寄存器证据确认可用（无卡状态下）

```
[pre]  ver=8901 caps=69EC0080 ps=01FF0000 pwr=00 clk=0000
       card_in=1  cmd_line=1  dat_lines=F  err_int=0000        <- 卡座空，靠 pad 上拉读高
       controller soft-reset 通过
       clock: internal clock stable, SD clock on @~390 kHz     <- CLK=0x8007
[post] ps=019F0000  pwr=0F  clk=8007
```
即：SDHCI 控制器存活（版本 0x8901）、寄存器可读可写、内部时钟可稳定、SD 总线已加电、
DAT/CMD 线均为高（总线空闲）。

## 4. 还差的一步（插卡后做）

没插卡时（固件已实测输出）：

```
[9] SD card (SD0 @0xE0100000, MIO40-45 -> TXS02612 -> microSD)
  [pre] ver=8901 caps=69EC0080 ps=01FF0001 pwr=0F clk=0000
  [pre] card_in=1 cmd_line=1 dat_lines=F err_int=0000
  bring-up 1: pres=019F0001 clk=8007
    CMD inhibit still set, retrying        <- 上一轮遗留的命令占住控制器
  bring-up 2: pres=019F0000 clk=8007       <- 复位+重新加电后清了，总线空闲
  CMD0 GO_IDLE_STATE    : rc=-1 err=FFFF
  CMD8 SEND_IF_COND     : rc=-1 err=FFFF
  -> no card answering (insert a microSD, then press 9 again)
```

说明：`CMD inhibit`（PRES bit0）会被上一次遗留的未完成命令占住，控制器在
`rst -processor` 后不会自动清；固件里已加“复位−加电−开时钟”最多 3 次重试，
只有真正清干净才继续，所以不会再把它误判成“卡不来应答”。

未插卡时 `CMD8` 既不完成也不报错（NORM/ERR 都为 0，CMD 寄存器回读确认写入已生效
`CMDBACK=0x081A`，但命令 FSM 一直挂在 in-flight）。这一现象在空卡座 + arasan 主机上
可以解释为“等不到卡应答、又没触发 response timeout”。**插卡后必须先看这一条**：
若插卡后 CMD8 能拿到 R7=...1AA，则一切正常；若仍是 in-flight，再按下一节排查。

插卡后按串口菜单 `9`（或重新下载镜像让它自检），期望看到：

```
CMD8  ... R7 = 000001AA   <- 卡回声 pattern，CMD 线通
ACMD41 OCR ready=1 hcs=1  <- SDHC/SDXC
CMD2/CMD3/CMD9/CMD7 全部 rc=0，RCA=xxxx
RESULT: SD OK type=... hcs=...
```

注意：**CMD0 在无卡时也不完成**（这是本次留下的唯一疑点）。因此插卡后若 CMD8 仍无应答，
先怀疑“命令根本没发出去”而不是“卡坏”，排查顺序：
1. 读回 CMD 寄存器（0x0E）确认写入生效（app 里已有打印）；
2. 读 `PRES(0x24)` bit0 = Command Inhibit 是否卡住；
3. 把 `CLK_CTRL(0x2C)` 分频改大（0x8007 → 更慢）再试；
4. 必要时直接调 XSdPs 驱动（`XSdPs_CardInitialize`），但**空卡座时它会死等，不要放进开机自检**。

## 5. 两条独立的验证通道

- **串口（COM3, 115200）**：`demo_app` 自检 + 菜单，按 `9` 复跑 SD 测试。
- **JTAG（无需固件）**：`scratch/sd_jtag2.tcl`（已复制到本目录 `tools/sd_jtag_init.tcl`）
  `xsdb tools/sd_jtag_init.tcl` —— 直接从 JTAG 驱动 SDHCI 走 CMD0/CMD8/ACMD41/CMD2/3/9/7，
  不依赖 app 与串口，适合当“硬件到底行不行”的裁判。
- **RAM 日志**：app 里 SD 测试同时把结果写进 `g_slog`（DRAM），串口坏了也能 `mrd` 读出来。

## 6. 后面跑 Linux 需要的设备树要点（Zynq-7000）

```dts
&sdhci0 {
    status = "okay";
    /* 无卡检测引脚：不要写 cd-gpios；用 broken-cd 让内核按“常在位”处理，
       否则内核等 CD 中断永远认不到卡 */
    broken-cd;
    /* 无写保护：不要写 wp-gpios */
    bus-width = <4>;
    /* 卡座常供电、无 regulator 控制；如做 regulator 需 fixed 3.3V */
    disable-wp;
};
```
- 内核驱动：`sdhci-of-arasan` / `sdhci-of-dwcmshc` 不适用，Zynq 用 `sdhci` + `arasan,sdhci-8.9a`
  兼容串（BSP 里 `XPAR_XSDPS_0_COMPATIBLE = "arasan,sdhci-8.9a"`）。
- 时钟：`clkc` 提供 `sdio0` 100MHz，`assigned-clock-rates` 不需要手改。
- 启动介质：QSPI 是 W25Q256（32MB，MIO1-6），SD 可做 rootfs 或整盘启动；
  BOOT.BIN 里 FSBL 的 ps7_init 已经包含 SD0 配置，**换 Linux 后无需再改 PS 配置**。
- 注意 TXS02612 时钟通道上限 60MHz：SD 高速模式 50MHz 可用，SDR104/200MHz 不可用，
  设备树里 `max-frequency` 建议 ≤ 50000000。

## 7. 本轮修掉的固件问题（与 SD 无关但卡住了所有调试）

`demo_app` 用 `-mfloat-abi=hard` 编译，`xil_vprintf()` 入口有 `vpush {d8}`；
而 `rst -processor` + `ps7_init` 之后 **CPACR/FPEXC 没有使能 VFP**，
于是第一次 `xil_printf` 就触发未定义指令异常。又因为 `lscript.ld` 把 `.vectors`
放在 `.text`（0x100000，DDR），A9 的异常向量仍在 0x0（OCM 空区），
所以表现为“串口无输出、CPU 在 OCM 里乱跑”。

修法（`demo_main.c` main 开头）：使能 CP10/CP11 + FPEXC.EN；另外在 UART 初始化后
补一次 `TX_DIS → RXRST|TXRST → TX_EN`，清掉 BSP 复位残留的 pending-break/FIFO-full 状态。
