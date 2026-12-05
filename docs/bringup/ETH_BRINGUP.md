# 以太网（GEM0 + RTL8211E）调试记录

板卡：xc7z010clg400-1 / 工程 `zynq7010_periph_demo`
两条实现并行：
- 自研裸机段：`vitis/demo_app/src/demo_main.c`（菜单键 `8`，`./build_app.sh 9 0x020 1`）
- **官方 lwIP 2.2.0**：`vitis/lwip_app/`（`./build_lwip.sh`，`xsdb tools/run_lwip.tcl`）

## 1. 硬件事实（网表 + IO 分配表）

- PHY = **U12 RTL8211E-VB-CG**，与参考项目同型号族
  - ALINX AX7010：RTL8211E-VL
  - QMTECH ZYNQ7010（provoostkris/xilinx_zynq）：RTL8211E-VL
  - 本板：RTL8211E-**VB**（RGMII 侧 VDDIO 走 1V8，pin15/21）
- RGMII 走 PS MIO（IO 表 `板子IO分配.xlsx` 与 `Netlist_PCB_zynq_mini_2026-10-14.enet` 一致）：

| MIO | 球号 | 网络 | 方向 |
|-----|------|------|------|
| MIO16 | A19 | PHY_TX_CLK | O |
| MIO17 | E14 | PHY_TXD0 | O |
| MIO18 | B18 | PHY_TXD1 | O |
| MIO19 | D10 | PHY_TXD2 | O |
| MIO20 | A17 | PHY_TXD3 | O |
| MIO21 | F14 | PHY_TXCTL | O |
| MIO22 | B17 | PHY_RX_CLK | I |
| MIO23 | D11 | PHY_RXD0 | I |
| MIO24 | A16 | PHY_RXD1 | I |
| MIO25 | F15 | PHY_RXD2 | I |
| MIO26 | A15 | PHY_RXD3 | I |
| MIO27 | D13 | PHY_RXCTL | I |
| MIO52 | C10 | PHY_MDC | O |
| MIO53 | C11 | PHY_MDIO | I/O |

- `PHY_NRST`（U12 pin29）只有 R87 4.7k 上拉 + RC，**不受任何 GPIO 控制**。
- `pcw.dtsi`：`phy-mode = "rgmii-id"`，`enet-clk-freq-hz = 125000000`，
  `enet-slcr-1000mbps-div0 = 8`、`div1 = 1`。

## 2. 已修复的真实缺陷

1. **`ps_repair()` 把 ps7_init 的 MIO 配置改坏了**
   旧代码写 MIO16-21 = `0x0302`、MIO22-27 = `0x0303`（凭空编的值），
   而 Vivado 的 `ps7_init.c` 要求 `0x1202` / `0x1203`。
   MDIO 是慢速信号所以还能用，RGMII 高速组被打坏。
   现改为逐条写入 ps7_init 的权威值（含 MIO0 = `0x1600`）。

2. **TX 描述符的 `USED` 位语义弄反**
   `xemacps_bd.h`：*"Software clears this bit to enable the buffer to be read by
   the hardware"*。`XEmacPs_BdRingAlloc()` 会留下 `USED=1`，交给硬件前必须
   `XEmacPs_BdClearTxUsed()`；漏掉这一步 DMA 认为无活可干，每次发送都超时。

3. **缺少 RTL8211E 的 rgmii-id 内部延迟**
   `pcw.dtsi` 声明 `phy-mode = "rgmii-id"`，要求 PHY 内部加 TX/RX 2ns 延迟。
   按 Linux `rtl8211e_config_init()` 序列实现（`rtl8211e_rgmii_id()`）：
   page 7 → 子页 0xa4 → reg `0x1c` 置 bit13(ctr) | bit12(TXDLY) | bit11(RXDLY)。

4. 补上官方启动流程 `XEmacPs_Start()`（此前只调 `SetOptions`）。

## 3. 仍未解决的问题：GEM 的 MAC/DMA 域完全不动作

### 证据

| 观测 | 结果 | 含义 |
|------|------|------|
| MDIO 读 PHY ID | `0x001C/0xC915`（RTL8211E） | 寄存器域 + MDIO 正常 |
| `BMSR=0x796D`、`PHYSTS=0xAD02` | link UP，1000M full | PHY↔PC 链路正常 |
| `NWCTRL` | `0x1C`（TXEN+/**RXEN**/MDEN） | TX/RX 已使能 |
| `RXQBASE` / `TXQBASE` | `0x00121140` / `0x00121100` | 指向正确且 64B 对齐 |
| TX BD 手工置 `USED=0 + LAST + len`，写 `STARTTX` | BD 内容**从不变**，`TXSR=0` | **DMA 一次都没取过描述符** |
| `RXSR` / `RSC`（收字节计数） | 恒 0 | RX 完全没收到任何帧 |
| MAC 内部环回（`NWCTRL.loopback`） | 同样不动 | 与 PHY/RGMII 无关，MAC 自身不动 |
| `DMACFG` | `0x00180F04`，低 5 位只读 | 地址宽度由硬件固定，非配置错误 |
| `GEM0_CLK_CTRL` 扫描 `div=8/3/0/6/10/12` | 全部无反应 | 不是分频问题 |
| queue base 正常/对调 | 均无反应 | 不是寄存器偏移问题 |
| TRM 最小序列（清 TXSR/RXSR/IDR/ISR → 写 qbase → NWCFG → TXEN/RXEN → STARTTX） | 无反应 | 不是 BSP 污染 |
| `ps7_init.c` 177 条 MASKWRITE 逐条比对 | 仅 4 处不一致：UART/GPIO（运行期正常改动）、MIO0（已修）、DDR PHY 1 bit | **GEM 相关寄存器全部符合** |
| L2CC 地址过滤 `0x40000001..0xFFF00000` | DDR（0x0-0x3FFFFFFF）不在安全区内 | 不是 TrustZone 挡住 DMA |

### 结论

软件层面（PS7 配置、MIO、时钟、描述符、驱动序列、BSP、TRM 最小序列）全部核对无误，
但 **GEM 的 MAC/DMA 时钟域始终没有活动**：寄存器可读写、MDIO 可通（都是 hclk 域），
MAC 域（DMA、发送、接收、内部环回）全部冻结。

两套完全独立的实现（自研裸机 + 官方 lwIP 2.2.0 移植）给出同样结果，
这也排除了“自研代码写错”的可能。

最可能是 **RGMII 参考时钟没有真正到达 MAC**——Zynq 的 GEM 在 RGMII 模式下，
若 RX 时钟（PHY 送来的 `PHY_RX_CLK`）缺失，MAC 的时钟使能不会产生，DMA 就永远不启动，
这与"寄存器正常、DMA 冻结、连内部环回都不动"完全吻合。

### 下一步（需要硬件手段或另一份已知可用的镜像）

1. **示波器/逻辑分析仪量两个球**（板上 PHY 旁边的测试点或 U5 焊盘）：
   - `A19` = PHY_TX_CLK（期望 125 MHz，1000M 模式）
   - `B17` = PHY_RX_CLK（期望 125 MHz，PHY 送来）
   只要有一个没有 125 MHz，就锁定为时钟链问题。
2. 若两个时钟都在：用厂商已验证的镜像（厂商 PetaLinux / QSPI 里那份）跑一次
   `ifconfig`，确认硬件本身能收发；能通说明差异在 PS 配置细节，不通则硬件问题。
3. 若 RXC 缺失：查 PHY 的 RGMII 模式 strap（RTL8211E 的 TXDLY/RXDLY/PHYAD 都靠
   上电 strap 引脚），确认这颗 VB 版本的 strap 电阻与参考板一致。


## 4. 官方 lwIP 2.2.0 集成（`vitis/lwip_app/`）

Vitis 2026.1 的库机制里 **lwIP 对 ps7_cortexa9_0 不可用**：
`domain.get_applicable_libs()` 只有 `xilffs/xilflash/xilrsa/xilskey/xiltimer`；
`set_lib(lib_name="lwip220")` 报 *not valid for the given processor*；
`create_app_component(template="lwip_echo_server")` 报找不到 lwip220 源码；
且 **xsct 在 2026.1 已禁用**（只能用 Python 接口）。
因此把 lwip220 源码直接编进手写构建：

- 源码：`Vitis/data/embeddedsw/ThirdParty/sw_services/lwip220_v1_4/src`
  （lwIP 2.2.0 核心 + `contrib/ports/xilinx`：`xemacpsif` 驱动、`xpqueue`、`sys_arch_raw`）
- 自建：`src/lwip_app_main.c`（RAW API、NO_SYS=1、轮询 `xemacif_input` +
  `sys_check_timeouts`、TCP echo 端口 7）、`src/lwipopts.h`（关 socket/netconn、关 DHCP、
  `MEMP_NUM_SYS_TIMEOUT 8`）、`src/xlwipconfig.h`（仅 GEM、32 BD）、`src/xtopology.c`、
  `src/mac_align.c`、`src/safe_libc.c`
- 构建期补丁：`tools/patch_lwip_port.py` 写 `build/patched/`，**不改 Vitis 安装目录**

手写构建踩过的坑（都已在脚本/源码里修好）：

| 现象 | 原因 | 处理 |
|---|---|---|
| 链接找不到 `libxilstandalone.a` 等 | BSP 重建后改为单库 `lib/libxil.a` | 链接 `libxilstandalone.a` + `libxiltimer.a` + `libxil.a` |
| 一进 `xemac_add` 就 PC=0x108 | 未设 VBAR（`boot.S` 没被编进来），异常全跳 0x0 | main 开头写 VBAR（cp15 c12） |
| 异常处理器里再 fault | ABT/UND/IRQ 模式 sp=0 | `setup_exception_stacks()` |
| `XEmacPs_SetMacAddress` 对齐异常 | 预编译库按 32 位读 `netif->hwaddr`（该字段 2 字节对齐） | 补丁改传对齐副本 `mac_aligned()` |
| lwIP 内部 memcpy 对齐异常 | newlib memcpy 按字拷贝到未对齐目标 | 覆盖为按字节版（`safe_libc.c`） |
| `Xil_Assert` 死循环 | PHY 检测返回 0 → `XEmacPs_SetOperatingSpeed(0)` 断言 | 补丁把非法速度夹到 1000 |
| MDIO 读到脏值（identity=0x10CE8C） | 端口在 `XEmacPs_Start()` 前做 PHY 检测，此时 `NWCTRL.MDEN` 未置 | 补丁在 `init_emacps()` 补写 MDEN |
| `sys_now()` 未定义 | 端口 `sys_arch.c` 用 FreeRTOS tick | 自实现，读 Cortex-A9 全局定时器 0xF8F00200 |

当前状态：lwIP **能完整启动**，串口输出

```
=== lwIP 2.2.0 (stock Xilinx port) on GEM0 ===
  netif up: MAC 00:0a:35:01:02:03  IP 169.254.161.100  port 7
  polling (no interrupts): xemacif_input + sys_check_timeouts
```

但 ping 仍不通，运行中实测 GEM：

```
NWCTRL=0x0000001C  NWCFG=0x010B24C2
TXQBASE=0x00610000 RXQBASE=0x00600000
TXSR=0  RXSR=0  ISR=0  RSC(收字节)=0
```

即**官方栈下 DMA 同样一次都不动**，与自研代码现象完全一致。

## 5. 复跑方式

```bash
# 自研段
cd vitis/demo_app && ./build_app.sh 9 0x020 1 && xsdb ../../tools/run_app.tcl

# 官方 lwIP
cd vitis/lwip_app && ./build_lwip.sh && xsdb ../../tools/run_lwip.tcl
# 下载并运行
# PC 侧（USB 网卡在 169.254.161.220/16 自动地址）
ping 169.254.161.100
```

寄存器级复跑脚本（不依赖串口）：

- `C:/Users/Simon/AppData/Local/hermes/cache/scratch/gem_min2.tcl` — TRM 最小序列 + 发送轮询
- `.../gemfull.tcl` — GEM 寄存器全量 dump
- `.../psinit_cmp.tcl` — ps7_init 与实际寄存器逐条比对
- `.../txdma2.tcl` — 手工 arm TX BD 并观察硬件是否清零 USED
- `.../mdio_now.tcl` — JTAG 直读 PHY（确认 MDIO 本身可用）
- `.../gem_lwip.tcl` — lwIP 运行中的 GEM 状态

## 最终结论：以太网通了（2026-10-25）

冷启动（QSPI flash → FSBL → PL → lwip_app）实测：

```
ping 169.254.161.100  ->  10/10 收到，0% 丢包，RTT 1-2 ms
TCP 169.254.161.100:7 ->  发 "cold-boot-ok" 回 "cold-boot-ok"
```

### 两个真正的根因（都在自写应用里，不在 PHY/MAC）

1. **`Xil_ExceptionEnable()` 调用过早** —— `lwip_app_main.c` 在注册任何 IRQ 处理器之前就
   全局开中断。只要有一个挂起中断进来，就跳 `Xil_ExceptionNullHandler` 死循环：
   `PC=0x0010E358`、`LR=0x00100028(IRQHandler)`、`CPSR` 的 I 位为 0。
   这是"有时能通、有时一声不响"的来源。纯轮询设计不应开 IRQ。
2. **`Xil_DCacheEnable()` 破坏 BD 环一致性** —— Xilinx lwIP 端口把 BD 环放在
   `emac_bd_space`，靠 `Xil_SetTlbAttributes()` 标成非缓存；它改的是 **BSP 自己的页表**，
   而 flash 启动后生效的是 **FSBL 建的页表**，属性改动无效。BD 写入滞留在 D-cache，
   MAC 读到旧描述符 → `RXSR=0x02`（RX used bit read）、`RSC=0`、`RXQBASE` 指向的 BD 地址为 0。

两处都去掉（轮询 + 不开 cache）后，冷启动稳定收发。取舍：DCache 关闭会牺牲吞吐，
需要高性能时再正经做一份 MMU 页表 + `Xil_SetTlbAttributes` 指向活动表。

### 已排除的假设

- **RTL8211E RGMII delay 不需要软件配置。** TXDLY/RXDLY 是 strap 引脚（RTL8211E-VB：RXD3=TX
  Delay、RXD2=RX Delay），器件复位时锁存进配置寄存器；没有连续可调范围，`rgmii-id` 也没有
  需要"取中值"的参数。实测 page7/subpage 0xA4/reg 0x1C 默认 `0xBD77`（bit13 ctrl、bit12 TX、
  bit11 RX 全开），一直是对的。
- **PHY 链路正常**：`BMSR=0x796D`、`PHYSTS=0xAD02`，1000 Mbps 全双工。
- **Vivado 的 cfgmem 路径与本板无关**：缺 `qspi_*.bit` 辅助文件。

### 调试期踩到的工具坑（会影响结论可信度）

- JTAG 写 MDIO 的编码是 **`0x50020000 | phy<<23 | reg<<18 | data`**（BSP
  `XEMACPS_PHYMNTNC_OP_MASK=0x40020000` + `OP_W_MASK=0x10000000`）。之前用
  `0x40020000`（无操作）做"写"，读回始终不变，据此得到的"PHY 不回写"结论是错的。
- **停止 CPU 会冻结应用的轮询**：扫描脚本里 `catch {stop}` 会让后续 ping 全部失败，
  MDIO 访问走 AHB 口时不需要停机。
- python `subprocess(text=True)` 读中文 Windows 输出会 UnicodeDecodeError，用 bytes + latin-1。
