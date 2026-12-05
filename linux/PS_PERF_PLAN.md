# PS 性能配置（ARM / DDR）— 下一阶段任务

记录 2026-11-01 用户提出的需求与已核实的硬件事实，动手时照此执行。

## 1. 需求

- ARM 与 DDR 频率跑满（"7010 按 -3 的性能"）
- DDR 时序按板上真实器件配置，参考
  `C:\Users\Simon\hermes-workspace\ZYNQ-mipi-Pi\M15T4G16256A(2C).pdf`

## 2. 已核实的硬件事实

### 器件

| 项 | 值 | 来源 |
|---|---|---|
| FPGA | `xc7z010clg400-1`（speed grade **-1**，商业级 0–85 °C） | `.xpr` |

### DDR 颗粒（板上实物）

| 项 | 值 |
|---|---|
| 型号 | **M15T4G16256A–DEBG2C**（ESMT） |
| 容量/组织 | 4 Gb，x16 |
| 速度等级 | **DDR3(L)-1866，CL-tRCD-tRP = 13-13-13，最高 933 MHz** |
| 供电 | 1.35 V / 1.5 V（DDR3L） |
| 同系列最高档 | M15T4G16256A–EFBG2C：DDR3(L)-2133（14-14-14），1066 MHz |

> 结论：**DRAM 本身不是瓶颈**，限制在 Zynq-7000 PS 的 DDR PHY。

### Zynq-7000 PS 频率上限（DS187）

| Speed grade | ARM | DDR3 |
|---|---|---|
| **-1（本板）** | 667 MHz | 1066 Mb/s（533 MHz） |
| -2 | 766 MHz | 1333 Mb/s（667 MHz） |
| -3 | 866 MHz | 1333 Mb/s（667 MHz） |

### 当前 Vivado PS7 配置（design_1 / design_fb）

| 参数 | 当前值 |
|---|---|
| `PCW_APU_PERIPHERAL_FREQMHZ` | 666.666666（= -1 上限） |
| `PCW_CPU_PERIPHERAL_CLKSRC` | ARM PLL |
| `PCW_UIPARAM_DDR_FREQ_MHZ` | 533.333333（= -1 上限，DDR3-1066） |
| `PCW_UIPARAM_DDR_PARTNO` | `MT41K256M16 RE-15E`（DDR3-1333 档，Micron） |
| `PCW_UIPARAM_DDR_MEMORY_TYPE` | DDR 3 (Low Voltage) |
| `PCW_UIPARAM_DDR_BUS_WIDTH` | 16 Bit |
| `PCW_UIPARAM_DDR_ECC` | Disabled |
| `PCW_UIPARAM_DDR_ADV_ENABLE` | 1（手工时序 + 板级延迟 0.4 ns/DQS-to-CLK） |
| FCLK0/1/2/3 | 200 / 50 / 50 / 50 MHz |

也就是说现行配置**已经是 -1 硅片的满频**。

## 3. 目标配置（-3 性能）

| 参数 | 目标值 | 说明 |
|---|---|---|
| `PCW_APU_PERIPHERAL_FREQMHZ` | 866.666666 | -3 规格；**-1 硅片超规格** |
| `PCW_UIPARAM_DDR_FREQ_MHZ` | 666.666666 | DDR3-1333；**-1 PS PHY 标称上限 1066** |
| `PCW_UIPARAM_DDR_PARTNO` | 保持 `MT41K256M16 RE-15E` | DDR3-1333、CL9 档；ESMT 颗粒 1866 等级 → 时序余量充足 |
| DQS-to-CLK / board delay | 需重新评估 | 666 MHz 下 0.4 ns 的通用值可能不够，建议按实际走线重算或做 DDR 眼图扫描 |

### 3.1 DRAM 时序参数（规格书原值，读图确认）

来源：`M15T4G16256A(2C).pdf`，Speed Bin **DDR3(L)-1866 (13-13-13)**，第 141–150 页。
（该电压/速度 bin 的时序在更低频率下同样有效，见第 145 页 Note 6。）

| Symbol | 值 | 页 |
|---|---|---|
| tAA | 13.91 ns | 143 |
| tRCD | 13.91 ns | 143 |
| tRP | 13.91 ns | 143 |
| tRC | 47.91 ns | 143 |
| tRAS(min) | 34 ns | 143 |
| tWR | 15 ns | 149 |
| tRTP | max(4tCK, 7.5 ns) | 149 |
| tWTR | max(4tCK, 7.5 ns) | 149 |
| tRRD | max(4tCK, 6 ns) [-1866 bin] | 149 |
| tFAW | 35 ns [-1866 bin] | 149 |
| tRFC | **260 ns** | 141 |
| tREFI | 7.8 µs (0–85 °C) / 3.9 µs (85–95 °C) | 141 |
| tMOD | max(12 tCK, 15 ns) | 149 |
| tMRD / tCCD | 4 nCK | 149 |
| tDLLK | 512 nCK | 149 |
| Supported CL / CWL（-1866 bin） | CL 6,7,8,9,10,11,13 / CWL 5,6,7,8,9 | 143 |

### 3.2 换算成寄存器时钟数（按 tCK 取整，向上）

**DDR3-1333（666.67 MHz 时钟，tCK = 1.500 ns）** — 目标

| 参数 | 时钟数 | 校验 |
|---|---|---|
| CL / CWL | **10 / 7** | CL·tCK = 15.00 ns ≥ tAA 13.91 ✓ |
| tRCD / tRP | 10 / 10 | 15.00 ns ✓ |
| tRAS / tRC | 23 / 32 | 34.5 ns ✓ / 48.0 ns ✓ |
| tWR | 10 | 15.0 ns ✓ |
| tRTP / tWTR | 5 / 5 | 7.5 ns ✓ |
| tRRD / tFAW | 4 / 24 | 6.0 / 36.0 ns ✓ |
| tRFC | 174 | 261 ns ≥ 260 ✓ |
| tMOD / tMRD / tCCD / tCKE | 12 / 4 / 4 / 3 | — |

> 注意 CL 只能取 **10**：CL=9 → 13.5 ns **< tAA 13.91**，不合法。

**DDR3-1066（533.33 MHz 时钟，tCK = 1.875 ns）** — 当前 -1 满频

| 参数 | 时钟数 |
|---|---|
| CL / CWL | **8 / 6**（CL·tCK = 15.0 ns ✓；CL=7 → 13.1 ns ✗） |
| tRCD / tRP / tRAS / tRC | 8 / 8 / 19 / 26 |
| tWR / tRTP / tWTR / tRRD / tFAW | 8 / 4 / 4 / 4 / 19 |
| tRFC / tMOD | 139 / 12 |


## 4. 风险（必须写清）

> **2026-11-01 更新（已核实芯片丝印为 -3）**
>
> | 结论 | 依据 |
> |---|---|
> | 器件改为 **`xc7z010clg400-3`** | 用户确认丝印；Vivado 该型号可用 |
> | **ARM → 866.666 MHz**（合规） | -3 规格上限，已写入 design_1 的 PS7 |
> | **DDR 只能 533.333 MHz（1066）** | PS7 IP 硬性拒绝 >534：`out of range {200.000000, 534.000000}`。**7Z010 的 PS DDR3 PHY 上限就是 DDR3-1066，与速度等级无关**（1333 要 7Z030 以上 + -2/-3） |
> | DDR 时序改为 **PARTNO=Custom** 手工填 | 所有预置 4Gb x16 条目都让 IP 算出 CL=7/tRCD=7（13.125 ns），短于我颗 ESMT 的 13.91 ns；Custom 下填 CL=8/CWL=6/tRCD=8/tRP=8/tRAS=19/tRC=26/tFAW=19/tWR=8（= 3.2 节的 1066 档）|
> | 几何 | row=15 / col=10 / bank=3 / x16 → 2^15·2^10·2^3·2B = **512 MB** |

- ~~超规格~~：ARM 866 + PL 用 -3 模型都是合规的；**DDR 1333 在这颗芯片上做不到**（PHY 限制），不必再试
- DDR 校准：换代器件/改时序后仍应重跑 `PCW_UIPARAM_DDR_TRAIN_*` 与裸机 DDR 测试
2. **PS PLL 只是"能生成"该频率**，不代表硅片在该频率下工作正常；ARM 超频通常还能跑，DDR PHY 的风险明显更高（校准可能过但仍会偶发误码）。
3. **DDR 校准**：频率改变后必须重跑 `PCW_UIPARAM_DDR_TRAIN_*`（数据眼/读门控/写电平），并在裸机 DDR 测试里加长跑（现有 `[6] DDR` 菜单）。
4. 建议**保留一版 -1 满频的 bitstream/XSA 备份**，便于回退。

## 5. 执行步骤（动手时按序）

1. 备份当前 `vivado/zynqmini_fb.xsa`、`linux/sdt_fb/`（现已同时存在 `sdt_fb_old`/`sdt_fb_new`）。
2. 在 BD 的 PS7 上批量设置（**一次性 `-dict`**，否则 MIO IOTYPE 会因 bank 电压尚未设置而报错）：
   - `CONFIG.PCW_APU_PERIPHERAL_FREQMHZ {866.666666}`
   - `CONFIG.PCW_UIPARAM_DDR_FREQ_MHZ {666.666666}`
   - 如需 CL 明确指定：`CONFIG.PCW_UIPARAM_DDR_T_RCD` / `_T_RP` / `_T_RAS_MIN` / `_CL` 等（先让 Vivado 用器件库默认值，仅在 DDR 校准失败时才手工覆盖）。
3. 重新综合/实现 → 导出 XSA → `sdtgen.bat` → 重建 `boot.bin` → 重建镜像。
4. 上板验证顺序：
   - 串口 `dmesg | grep -i ddr`、`/sys/devices/system/cpu/cpu0/cpufreq`（ARM 频率）
   - 裸机 `[6] DDR` memtest 长跑（至少数分钟，覆盖高温）
   - 压力：`memtester 400M`、`stress-ng --cpu 2`，看是否出现 ECC/挂死
5. 若不稳：先降 DDR 回 533（保留 ARM 866）再试；仍不稳则整体回退 -1 满频。

## 6. 与当前工作的关系

本任务排在"HDMI 显示 + Linux 桌面"收官之后做。当前收尾项：
- `design_fb` 三个 bug 已修（XDC 未启用 / 像素复位恒有效 / CDC 未声明），WNS +3.118
- 待验证：X server 启动报 `(EE) Server terminated with error (1)`，需登录读 `/var/log/Xorg.0.log`
