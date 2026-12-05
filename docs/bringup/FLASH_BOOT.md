# QSPI 自启动（BOOT.bin）— zynq_mini / xc7z010

## 结论

`BOOT.bin` = **FSBL + design_1_wrapper.bit + lwip_app.elf**，已写入板载 QSPI（W25Q256FV），
断电重启后从 flash 自启动：FSBL 配置 PS → 装载 PL 比特流 → 运行应用。
验证方式：不下载任何东西，仅 `rst -system`，串口输出完整应用日志，且 `axi_gpio0/1 ok`
说明 PL 比特流同样来自 flash。

**当前 flash 镜像 = lwIP 回显服务器**（修好 IRQ/cache 两处后冷启动实测：ping 10/10、0% 丢包、
TCP 端口 7 回显正常）。要换成外设测试台：`tools/make_bootbin.sh demo` 再按下面流程烧一次即可，
两个镜像的构建脚本同一个。

## 关键事实

| 项 | 值 |
|---|---|
| Flash | W25Q256FV（Winbond，32MB） |
| PS QSPI 配置 | x4 / 单 SS，MIO1-6 |
| 启动模式寄存器 | `SLCR.BOOT_MODE = 0xF800025C`，`0x0`=JTAG，`0x1`=QSPI |
| 启动拨码 | 板上 **SW1**（DSIC02LSGET 双位） |
| 镜像大小 | 2,342,648 B（bootgen 剥掉 ELF 调试段，故小于三部分之和） |

`BOOT_MODE` 在**上电瞬间锁存**，拨了 SW1 不重新上电读到的仍是旧值——这是整个流程最容易踩的坑。

## 流程（已验证）

### 1. 生成 BOOT.bin

```bash
tools/make_bootbin.sh          # demo_app 版（默认）
tools/make_bootbin.sh lwip     # lwip_app 版
```
脚本用 `bootgen -arch zynq -w on` 打包 `[bootloader]fsbl.elf + .bit + app.elf`。

### 2. 烧写 —— 必须 JTAG 启动模式

Vivado 的 `program_hw_cfgmem` 在本机**不可用**：`Vivado/data/xicom/cfgmem/bitfile/`
整个目录不存在（缺 `qspi_xc7z010_pullnone.bit`），且器件库里没有 W25Q256（只有 `w25q256jw/jwm`，
且报 “not supported for device zynq7000”）。

Vitis 独立工具 `Vitis/bin/program_flash.bat` 可用，它走自带的 mini-u-boot 引擎
（`Vitis/data/xicom/cfgmem/uboot/zynq_qspi_x4_single.bin`），QE 位/擦除/写入/校验都由它处理：

```bash
program_flash.bat -f BOOT.bin \
  -fsbl vitis/demo_platform/zynq_fsbl/build/fsbl.elf \
  -flash_type qspi-x4-single -blank_check -verify -url tcp:localhost:3121
```

**但它要求板子处于 JTAG 启动**，否则打印：

```
BOOT_MODE REG = 0x00000001
WARNING: [Xicom 50-100] The current boot mode is QSPI.
Flash programming is not supported with the selected boot mode.
```

所以顺序是：

1. 断电 → SW1 拨到 JTAG → 上电（确认 `0xF800025C == 0x0`）
2. 跑 `program_flash` （实测 19 秒，`Flash Operation Successful`）
3. 断电 → SW1 拨回 QSPI → 上电
4. 验证：`xsdb` 读 `pc`，落在 `0x0010xxxx`（应用代码区）即已从 flash 运行

### 3. 验证结果（实测串口）

```
[0] uart1 up @115200, build stage 9
  Zynq-7010 periph demo  (xc7z010clg400-1, 512MB DDR3L)
[1] axi_gpio0 ok
[2] axi_gpio1 ok
...
--- all tests done ---
> key: 1-9/a = test, r = run all
```

## 备用方案（不需要改拨码）：PS 端烧写程序

`vitis/flash_writer/` + `tools/flash_bootbin.sh`：JTAG 把镜像灌进 DDR `0x08000000`，
控制块放 `0x07FFF000`（magic `0x464C5348`），应用自己用 QSPI 驱动擦写校验。

**已知缺陷**：`XQspiPs_PolledTransfer` 在 manual-CS 模式下每帧只真正传了 **4 字节** 命令/地址后的
**4 字节数据**，即每页只写入前 4 字节（实测 `read: FE FF FF EA FF FF...` vs
`want: FE FF FF EA FE FF FF EA FE...`），校验失败。若以后要用这条路，需要把命令和数据拆成两次传输
（FORCE_SSELECT 保持 CS）或改用 mini-u-boot 流程。

## 备注

- `vitis/demo_app/_ide/psinit/ps7_init.tcl` 会被 Vitis 清理；脚本已改用
  `vitis/demo_platform/export/demo_platform/hw/sdt/ps7_init.tcl`。
- Tcl 脚本里给 xsdb 的路径必须是 `C:/...` 风格，`/c/...` 的 MSYS 路径它读不到。
