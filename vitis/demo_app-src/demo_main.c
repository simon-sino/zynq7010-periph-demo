/*
 * demo_main.c - Zynq-7010 "zynq_mini" board peripheral demo
 *
 * Drives every peripheral reachable from the PS on this board:
 *   [1] PL LEDs + PL/PS keys      (AXI GPIO0, XGpioPs)
 *   [2] UART1 loopback            (MIO48/49 -> CH340E -> COM3)
 *   [3] EEPROM AT24C08C           (AXI IIC0, polled low-level API)
 *   [4] HDMI/DVI test patterns    (AXI GPIO1 -> hdmi_tx_top, 1024x768@60)
 *   [5] EMIO GPIO -> H2 header    (XGpioPs, 34-bit)
 *   [6] DDR3L memory test         (512 MB, marching + bandwidth)
 *   [7] Ethernet RTL8211E         (GEM RGMII MIO16-27, MDIO MIO52/53)
 *   [8] QSPI flash W25Q256FV      (MIO1-6, JEDEC ID + register read)
 *   [9] SD card                   (SD0, MIO40-45)
 *   [a] USB0 / USB3320            (ULPI MIO28-39, PHY reset on MIO46)
 *
 * Everything runs once at boot, then an interactive menu on COM3
 * (115200 8N1) re-runs any test.  All tests are polled - the design
 * wires no interrupts.
 *
 * Build: see ../build_app.sh
 */
#include <stdio.h>
#include <string.h>

#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"

/* Console retarget: the BSP's lightweight xil_printf was observed to run off
 * the end of its format string after a conversion on this build and stream
 * garbage to the UART (flood of 0x20).  newlib printf reaches the same UART
 * through the BSP _write -> outbyte retarget and behaves, so route every
 * console call through it. */
#if defined(USE_NEWLIB_PRINTF)
#define xil_printf printf
#endif
#include "xstatus.h"
#include "sleep.h"
#include "xtime_l.h"

#include "xgpio.h"
#include "xgpiops.h"
#include "xiic.h"
#include "xiic_l.h"      /* polled low-level API: XIic_Send/Recv/DynInit */
#include "xuartps.h"
#include "xemacps.h"
#include "xemacps_hw.h"  /* MDC_DIV_* */
#include "xemacps_bdring.h"
#include "xemacps_bd.h"
#include "xil_cache.h"
#include "xqspips.h"
#include "xsdps.h"
#include "xusbps.h"

/* Build stage: 0 = UART only (serial path check), 9 = full demo.
 * Every init step prints a marker so a bus hang can be located from the
 * last line seen on the console. */
#ifndef DEMO_STAGE
#define DEMO_STAGE 9
#endif

/* Which boot-time tests to run (bit per test).  Default runs everything
 * except EEPROM (bit 9) and QSPI (bit 6): the EEPROM path is still being
 * brought up, and QSPI boot/flash is already verified out-of-band. */
#ifndef TEST_MASK
#define TEST_MASK 0x1BF
#endif

/* ---------------- base addresses ---------------- */
#define LED_GPIO_BASE   XPAR_AXI_GPIO_0_BASEADDR   /* ch1=LED[3:0] out, ch2=PL key in */
#define HDMI_GPIO_BASE  XPAR_AXI_GPIO_1_BASEADDR   /* ch1=HDMI pattern[3:0] out */
#define IIC_BASE        XPAR_AXI_IIC_0_BASEADDR    /* AT24C08C */
#define UART1_BASE      XPAR_XUARTPS_0_BASEADDR
#define GEM_BASE        XPAR_XEMACPS_0_BASEADDR
#define QSPI_BASE       XPAR_XQSPIPS_0_BASEADDR
#define SD0_BASE        XPAR_XSDPS_0_BASEADDR
#define USB0_BASE       XPAR_XUSBPS_0_BASEADDR
#define GPIOPS_BASE     XPAR_XGPIOPS_0_BASEADDR

/* ---------------- board wiring ---------------- */
#define PS_KEY_PIN      0u     /* SW4 -> MIO0  (R136 4.7K pull-up, active low) */
#define USB_RST_PIN     46u    /* MIO46 -> USB3320 NRSET (active low) */
#define EMIO_FIRST_PIN  54u    /* EMIO bit0 = XGpioPs pin 54 (H2 header) */
#define EMIO_PINS       34u

/* AT24C08C: 1024 bytes, 10-bit word address; the A8 bit rides in
 * bit1 of the device address byte.  A1/A2 are hardwired to GND, so
 * the 7-bit address is 0x28 (A8=0) / 0x29 (A8=1). */
/* AT24C08C = 1 KiB in four 256-byte blocks.  The two block bits sit in the
 * slave address (A9 -> 8-bit bit2, A8 -> 8-bit bit1), i.e. bits[1:0] of the
 * 7-bit address, so 0x28..0x2B select blocks 0..3. */
#define EEPROM_SLAVE7(a) ((u8)(0x28u | (((a) >> 8) & 3u)))

/* DDR test region: 0x02000000 (well clear of the app @ 0x00100000) */
#define DDR_TEST_ADDR   0x02000000U
#define DDR_TEST_WORDS  16384U              /* 64 KB */
#define DDR_BAND_ADDR   0x03000000U         /* second 64 KB for bandwidth */

/* RTL8211E register map */
#define PHY_REG_BMCR    0x00u
#define PHY_REG_BMSR    0x01u
#define PHY_REG_ID1     0x02u
#define PHY_REG_ID2     0x03u
#define PHY_REG_PHYSTS  0x11u
#define PHY_BMSR_LINK   0x0004u
#define PHY_BMSR_ANEG   0x0008u

/* ---------------- instances ---------------- */
static XGpio     GpioLeds, GpioHdmi;
static XGpioPs   GpioPs;
static XIic      Iic;
static XUartPs   Uart;
static XEmacPs   Emac;
static XQspiPs   Qspi;
static XSdPs     Sd;
static XUsbPs    Usb;
static XUsbPs_Config *UsbCfg;

/* Boot progress counter: readable over JTAG (mrd) so a hang can be located
 * even when the UART console produces nothing usable.  1..9 = init steps,
 * 0x0A = init done, 0x10 = about to run the post-boot tests, 0x20 = in
 * test_sd(). */
volatile u32 g_boot;

/* ---------------- helpers ---------------- */

/* non-blocking key read from the menu UART (COM4 side) */
static int uart_getkey(void)
{
	if (XUartPs_IsReceiveData(UART1_BASE))
		return (int)(XUartPs_ReadReg(UART1_BASE, XUARTPS_FIFO_OFFSET) & 0xFF);
	return -1;
}

static void banner(void)
{
	xil_printf("\r\n");
	xil_printf("==============================================================\r\n");
	xil_printf("  Zynq-7010 periph demo  (xc7z010clg400-1, 512MB DDR3L)\r\n");
	xil_printf("  stdout: UART1 @115200 8N1 (CH340E, host COM3)\r\n");
	xil_printf("==============================================================\r\n");
}

/* ---------------- PS SLCR/MIO repair ----------------
 * The QSPI still holds an FSBL/ps7_init from a design with ENET0 and
 * SDIO0 disabled: it leaves GEM0's clock at the POR default (divider 0
 * = no clock), clears the GEM0/SD0 clock-activate bits and tri-states
 * every ENET0, SDIO0 and USB0 MIO pad.  Fix all of that at runtime so
 * this demo is self-contained.  Map per Zynq-7000 TRM (UG585) and the
 * Xilinx Zed ps7_init reference.
 */
#define SLCR_UNLOCK_REG  0xF8000008U
#define SLCR_LOCK_REG    0xF8000004U
#define SLCR_CLK_ACT     0xF800012CU   /* *_CPU_1XCLKACT bits */
#define SLCR_GEM0_CLK    0xF8000140U
#define SLCR_GEM0_RCLK   0xF8000138U
#define MIO_PAD(n)       (0xF8000700U + 4U * (n))

static void ps_repair(void)
{
	int i;
	u32 v;

	/* The MIO pad values that used to live here (0x302/0x303/0x380 ...) were
	 * invented; they overwrote the values Vivado's ps7_init.c programs and
	 * silently killed RGMII (MDIO kept working because it is slow, which is
	 * what made this so hard to see).  The authoritative values from
	 * ps7_init.c for this board are:
	 *     MIO16-21  RGMII TX group   0x1202
	 *     MIO22-27  RGMII RX group   0x1203
	 *     MIO28-39  USB0 ULPI busy  0x1204/0x1205
	 *     MIO40-45  SD0             0x1280
	 *     MIO52/53  MDIO/MDC        0x1280
	 * ps7_init already applies them, so this function must NOT touch pads.
	 * Only the clocks are re-asserted here, because the stale FSBL shipped on
	 * this board can leave GEM0 gated. */
	static const u32 pads[38][2] = {
		{ 16, 0x1202 }, { 17, 0x1202 }, { 18, 0x1202 }, { 19, 0x1202 },
		{ 20, 0x1202 }, { 21, 0x1202 },
		{ 22, 0x1203 }, { 23, 0x1203 }, { 24, 0x1203 }, { 25, 0x1203 },
		{ 26, 0x1203 }, { 27, 0x1203 },
		{ 40, 0x1280 }, { 41, 0x1280 }, { 42, 0x1280 }, { 43, 0x1280 },
		{ 44, 0x1280 }, { 45, 0x1280 },
		{ 52, 0x1280 }, { 53, 0x1280 },
		{ 0, 0x1600 }, { 1, 0x1602 }, { 2, 0x0602 }, { 3, 0x0602 },
		{ 4, 0x0602 }, { 5, 0x0602 }, { 6, 0x0602 }, { 7, 0x0600 },
		{ 8, 0x0600 }, { 9, 0x1600 }, { 10, 0x1600 }, { 11, 0x1600 },
		{ 12, 0x1600 }, { 13, 0x1600 }, { 14, 0x1600 }, { 15, 0x1600 },
		{ 48, 0x12E0 }, { 49, 0x12E1 }
	};

	Xil_Out32(SLCR_UNLOCK_REG, 0xDF0DU);
#if (DEMO_STAGE < 9)
	xil_printf("  r1 unlock ok\r\n");
#endif

	/* clocks only: 125 MHz GEM0 ref, RX clock gate, clock-activate bits */
	Xil_Out32(SLCR_GEM0_CLK, 0x00100801U);
	Xil_Out32(SLCR_GEM0_RCLK, 0x00000001U);
	v = Xil_In32(SLCR_CLK_ACT);
	Xil_Out32(SLCR_CLK_ACT, (v & ~0x00000440U) | 0x00000440U);

	/* pads: authoritative ps7_init values, written verbatim (idempotent) */
	for (i = 0; i < (int)(sizeof(pads) / sizeof(pads[0])); i++)
		Xil_Out32(MIO_PAD(pads[i][0]), pads[i][1]);

	Xil_Out32(SLCR_LOCK_REG, 0x767BU);
#if (DEMO_STAGE < 9)
	xil_printf("  r7 ps pads + clocks ok\r\n");
#endif
}

/* ---------------- [1] LEDs + keys ---------------- */
static void test_led_key(void)
{
	int i;
	u32 v;

	xil_printf("\r\n[1] LEDs + keys (AXI GPIO0 @ 0x%08X)\r\n",
		   (unsigned)LED_GPIO_BASE);
	XGpio_SetDataDirection(&GpioLeds, 1, 0x0);   /* ch1: LED[3:0] output */
	XGpio_SetDataDirection(&GpioLeds, 2, 0x1);   /* ch2: PL key input */

	XGpio_DiscreteWrite(&GpioLeds, 1, 0xF);      /* all on */
	usleep(400000);
	for (i = 0; i < 12; i++) {                   /* walking LED */
		XGpio_DiscreteWrite(&GpioLeds, 1, 1u << (i % 4));
		usleep(150000);
	}
	XGpio_DiscreteWrite(&GpioLeds, 1, 0);

	v = XGpio_DiscreteRead(&GpioLeds, 2);
	xil_printf("  PL key (SW3, FPGA M19):  %s\r\n",
		   (v & 1U) ? "RELEASED" : "PRESSED");
	v = XGpioPs_ReadPin(&GpioPs, PS_KEY_PIN);
	xil_printf("  PS key (SW4, MIO0):      %s\r\n",
		   v ? "RELEASED" : "PRESSED");
}

/* ---------------- [2] UART1 loopback ---------------- */
static void test_uart(void)
{
	const u8 msg[] = "Zynq UART1 loopback";
	u8 rx[32];
	size_t n = sizeof(msg) - 1, got = 0;
	long timeout;
	int ok = 1;
	size_t i;

	xil_printf("\r\n[2] UART1 (MIO48/49 -> CH340E -> COM3)\r\n");
	XUartPs_SetBaudRate(&Uart, 115200);

	/* local loopback: TX routed to RX inside the UART block,
	 * so this exercises the whole datapath without needing the pads */
	XUartPs_SetOperMode(&Uart, XUARTPS_OPER_MODE_LOCAL_LOOP);
	memset(rx, 0, sizeof(rx));
	XUartPs_Send(&Uart, (u8 *)msg, n);

	timeout = 0;
	while (got < n && timeout < 2000000L) {
		if (XUartPs_IsReceiveData(UART1_BASE)) {
			rx[got++] = (u8)(XUartPs_ReadReg(UART1_BASE,
					XUARTPS_FIFO_OFFSET) & 0xFF);
			timeout = 0;
		} else {
			timeout++;
		}
	}
	XUartPs_SetOperMode(&Uart, XUARTPS_OPER_MODE_NORMAL);
	g_boot = 1U;

	xil_printf("  baud 115200, sent %u bytes, looped back %u\r\n",
		   (unsigned)n, (unsigned)got);
	if (got != n) {
		ok = 0;
	} else {
		for (i = 0; i < n; i++)
			if (rx[i] != msg[i]) { ok = 0; break; }
	}
	xil_printf("  loopback verify: %s\r\n", ok ? "OK" : "FAIL");
}

/* ---------------- [3] EEPROM ---------------- */
static void test_eeprom(void)
{
	u8 wr[16], rd[16], pkt[17], wa;
	int i, blk, sent, recvd, pass = 0, fail = 0;
	XIic_Config *Cfg;

	xil_printf("\r\n[3] EEPROM AT24C08C (AXI IIC0 @ 0x%08X, 1 KiB = 4 x 256 B)\r\n",
		   (unsigned)IIC_BASE);

	Cfg = XIic_LookupConfig(IIC_BASE);
	if (Cfg == NULL) {
		xil_printf("  no config for IIC base 0x%08X\r\n", (unsigned)IIC_BASE);
		return;
	}
	if (XIic_CfgInitialize(&Iic, Cfg, Cfg->BaseAddress) != XST_SUCCESS) {
		xil_printf("  IIC init FAILED (bus held low?)\r\n");
		return;
	}
	xil_printf("  bus scan:");
	for (blk = 0; blk < 4; blk++) {
		u8 probe = 0xA5u;
		u8 sa = EEPROM_SLAVE7((u32)blk << 8);
		if (XIic_Send(IIC_BASE, sa, (u8 *)"\0", 0, XIIC_STOP) >= 0)
			xil_printf(" 0x%02X=ACK", sa);
		else
			xil_printf(" 0x%02X=--", sa);
		(void)probe;
	}
	xil_printf("\r\n");

	for (blk = 0; blk < 4; blk++) {
		u32 eeaddr = (u32)blk << 8;                 /* block base */
		u8 slave7 = EEPROM_SLAVE7(eeaddr);
		int ok = 1;

		for (i = 0; i < 16; i++)
			wr[i] = (u8)(0x5Au + i * 3u + blk * 0x11u);

		/* 16-byte page write: [word address][16 data] then STOP */
		pkt[0] = (u8)(eeaddr & 0xFFu);
		memcpy(&pkt[1], wr, 16);
		sent = (int)XIic_Send(IIC_BASE, slave7, pkt, 17, XIIC_STOP);
		usleep(20000);                              /* tWC <= 5 ms */

		wa = (u8)(eeaddr & 0xFFu);
		(void)XIic_Send(IIC_BASE, slave7, &wa, 1, XIIC_STOP);
		recvd = (int)XIic_Recv(IIC_BASE, slave7, rd, 16, XIIC_STOP);

		if (sent != 17 || recvd != 16) {
			ok = 0;
		} else {
			for (i = 0; i < 16; i++)
				if (rd[i] != wr[i]) { ok = 0; break; }
		}

		xil_printf("  block %d @0x%03X (7-bit 0x%02X): wr %d/17 rd %d/16 %s",
			   blk, (unsigned)eeaddr, slave7, sent, recvd,
			   ok ? "VERIFIED" : "FAIL");
		if (!ok) {
			xil_printf("  got:");
			for (i = 0; i < 16; i++) xil_printf(" %02X", rd[i]);
		}
		xil_printf("\r\n");
		if (ok) pass++; else fail++;
	}
	xil_printf("  --> %d/4 blocks verified%s\r\n", pass,
		   fail ? "  (check A2 pin / WP / pull-ups)" : "");
}

/* ---------------- [4] HDMI pattern ---------------- */
static void test_hdmi(void)
{
	static const char *const names[] = {
		"SMPTE colour bars", "horizontal gradient", "vertical gradient",
		"64px checkerboard", "colour cycle (8/frame)",
		"diagonal gradient", "white"
	};
	int i;

	xil_printf("\r\n[4] HDMI/DVI TX (AXI GPIO1 @ 0x%08X -> pattern[3:0])\r\n",
		   (unsigned)HDMI_GPIO_BASE);
	xil_printf("  1024x768@60Hz DVI signalling (TMDS only, no EDID)\r\n");
	XGpio_SetDataDirection(&GpioHdmi, 1, 0x0);
	for (i = 0; i <= 6; i++) {
		XGpio_DiscreteWrite(&GpioHdmi, 1, i);
		xil_printf("  pattern %d: %s\r\n", i, names[i]);
		usleep(2000000);
	}
	XGpio_DiscreteWrite(&GpioHdmi, 1, 0);
	xil_printf("  left on pattern 0 (colour bars)\r\n");
}

/* ---------------- [5] EMIO GPIO -> H2 header ---------------- */
static void test_emio(void)
{
	u32 rdb1 = 0, rdb2 = 0, exp;
	int ok = 1;

	xil_printf("\r\n[5] EMIO GPIO -> H2 2x20 header (34-bit)\r\n");

	/* Zynq-7000 pin table (XGpioPs_GetBankPin): pins 54-85 = EMIO[31:0]
	 * = bank 2, pins 86-117 = EMIO[63:32] = bank 3 */
	XGpioPs_SetDirection(&GpioPs, 2, 0x00000000U);   /* EMIO[31:0] out */
	XGpioPs_SetOutputEnable(&GpioPs, 2, 0xFFFFFFFFU);
	XGpioPs_SetDirection(&GpioPs, 3, ~(3U << 0));    /* EMIO[33:32] out */
	XGpioPs_SetOutputEnable(&GpioPs, 3, (3U << 0));

	exp = 0xAAAAAAAAU;
	XGpioPs_Write(&GpioPs, 2, exp);                  /* EMIO[31:0] */
	XGpioPs_Write(&GpioPs, 3, 0x2U);                 /* EMIO[33:32] = 10b */

	/* XGpioPs_Read() reads DATA_RO (the pad/EMIO input), not the output
	 * latch, so on the NC H2 pins it can only report noise.  Verify the
	 * latch itself via the DATA register at 0x40 + 4*bank. */
	rdb1 = Xil_In32(GPIOPS_BASE + XGPIOPS_DATA_OFFSET + 2U * XGPIOPS_DATA_BANK_OFFSET);
	rdb2 = Xil_In32(GPIOPS_BASE + XGPIOPS_DATA_OFFSET + 3U * XGPIOPS_DATA_BANK_OFFSET) & 3U;
	if (rdb1 != exp || rdb2 != 0x2U) ok = 0;
	xil_printf("  EMIO[33:0] 0xAAAAAAAA latch read/write: %s (latch=%08X.%X pad=%08X.%X)\r\n",
		   ok ? "OK" : "FAIL", (unsigned)rdb1, (unsigned)rdb2,
		   (unsigned)XGpioPs_Read(&GpioPs, 2), (unsigned)(XGpioPs_Read(&GpioPs, 3) & 3U));

	exp = 0x55555555U;
	XGpioPs_Write(&GpioPs, 2, exp);
	XGpioPs_Write(&GpioPs, 3, 0x1U);                 /* EMIO[33:32] = 01b */
	rdb1 = Xil_In32(GPIOPS_BASE + XGPIOPS_DATA_OFFSET + 2U * XGPIOPS_DATA_BANK_OFFSET);
	rdb2 = Xil_In32(GPIOPS_BASE + XGPIOPS_DATA_OFFSET + 3U * XGPIOPS_DATA_BANK_OFFSET) & 3U;
	if (rdb1 != exp || rdb2 != 0x1U) ok = 0;
	xil_printf("  EMIO[33:0] 0x55555555 latch read/write: %s (latch=%08X.%X pad=%08X.%X)\r\n",
		   ok ? "OK" : "FAIL", (unsigned)rdb1, (unsigned)rdb2,
		   (unsigned)XGpioPs_Read(&GpioPs, 2), (unsigned)(XGpioPs_Read(&GpioPs, 3) & 3U));

	XGpioPs_Write(&GpioPs, 2, 0);
	XGpioPs_Write(&GpioPs, 3, 0);
	xil_printf("  (EMIO cleared - H2 pins are NC, pad readback is meaningless)\r\n");
}

/* ---------------- [6] DDR3L memory test ---------------- */
static void test_ddr(void)
{
	volatile u32 *p = (volatile u32 *)DDR_TEST_ADDR;
	volatile u32 *dst = (volatile u32 *)DDR_BAND_ADDR;
	XTime t0, t1;
	u64 ticks_per_ms;
	u32 i, fail = 0;
	const u32 pats[4] = { 0x00000000U, 0xFFFFFFFFU, 0xAAAAAAAAU, 0x55555555U };

	xil_printf("\r\n[6] DDR3L memory test (0x%08X, %u KB)\r\n",
		   DDR_TEST_ADDR, DDR_TEST_WORDS * 4 / 1024);

	/* marching: write 00, verify+set FF, verify+set AA, verify+set 55 */
	for (i = 0; i < DDR_TEST_WORDS; i++) p[i] = 0x00000000U;
	for (i = 0; i < DDR_TEST_WORDS; i++) {
		if (p[i] != 0x00000000U) { fail++; break; }
		p[i] = 0xFFFFFFFFU;
	}
	for (i = 0; i < DDR_TEST_WORDS; i++) {
		if (p[i] != 0xFFFFFFFFU) { fail++; break; }
		p[i] = 0xAAAAAAAAU;
	}
	for (i = 0; i < DDR_TEST_WORDS; i++) {
		if (p[i] != 0xAAAAAAAAU) { fail++; break; }
		p[i] = 0x55555555U;
	}
	for (i = 0; i < DDR_TEST_WORDS; i++) {
		if (p[i] != 0x55555555U) { fail++; break; }
	}
	/* walking ones */
	for (i = 0; i < 32; i++) {
		u32 w = 1u << i;
		u32 j;
		for (j = 0; j < 64; j++) p[j] = w;
		for (j = 0; j < 64; j++)
			if (p[j] != w) { fail++; break; }
	}
	xil_printf("  marching + walking-ones: %s (%u errors)\r\n",
		   fail ? "FAIL" : "PASS", fail);

	/* bandwidth: calibrate the SCU timer against usleep, then memcpy */
	XTime_GetTime(&t0);
	usleep(1000);
	XTime_GetTime(&t1);
	ticks_per_ms = (u64)(t1 - t0);

	for (i = 0; i < DDR_TEST_WORDS; i++) p[i] = i * 0x04030201U;
	XTime_GetTime(&t0);
	memcpy((void *)dst, (const void *)p, DDR_TEST_WORDS * 4);
	XTime_GetTime(&t1);
	{
		u64 t = (u64)(t1 - t0);
		u32 us = (u32)((t * 1000U) / ticks_per_ms);
		u32 kbps = t ? (u32)(((u64)DDR_TEST_WORDS * 4U * ticks_per_ms *
				     1000U) / t / 1024U) : 0U;
		xil_printf("  64KB memcpy: %u us -> %u KB/s\r\n",
			   (unsigned)us, (unsigned)kbps);
		/* verify */
		for (i = 0; i < DDR_TEST_WORDS; i++)
			if (dst[i] != i * 0x04030201U) break;
		xil_printf("  copy verify: %s\r\n",
			   (i == DDR_TEST_WORDS) ? "OK" : "FAIL");
	}
	for (i = 0; i < DDR_TEST_WORDS; i++) p[i] = 0;
}

/* ---------------- [7] Ethernet ----------------
 * PHY/MDIO bring-up, link decode, and (optionally) a tiny ARP + ICMP
 * responder so the board answers ping on the wire.
 *
 * The BD rings below are built with the BSP's own XEmacPs_BdRing* API, i.e.
 * the same code path the reference projects (provoostkris/xilinx_zynq,
 * ALINX AX7010) use.  The earlier "ring API faults" symptom turned out to be
 * the unaligned-access bug: newlib's memcpy/memset do unaligned word
 * accesses and this core raises a data abort on them, so all frame building
 * goes through the byte-wise eth_copy/eth_fill helpers.
 */
#ifndef ETH_PACKET_TEST
#define ETH_PACKET_TEST 0
#endif

#define ETH_BD_NUM      4
#define ETH_FRAME_MAX   1600

/* board identity on the wire (PC NIC sits on 169.254.161.0/16) */
#define BOARD_IP0 169
#define BOARD_IP1 254
#define BOARD_IP2 161
#define BOARD_IP3 100

static XEmacPs_Bd TxBdStore[ETH_BD_NUM] __attribute__((aligned(64)));
static XEmacPs_Bd RxBdStore[ETH_BD_NUM] __attribute__((aligned(64)));
static u8 TxFrame[ETH_FRAME_MAX] __attribute__((aligned(64)));
static u8 RxFrame[ETH_BD_NUM][ETH_FRAME_MAX] __attribute__((aligned(64)));
static const u8 MyMac[6] = { 0x00, 0x0A, 0x35, 0x01, 0x02, 0x03 };

static u16 EthLinkSpeed;        /* negotiated speed, 0 = link down */
static int EthMacUp;
static unsigned ArpReplies, IcmpReplies, RxFrames, TxDone, TxFail, RxDropped;

static void eth_net_poll(void);

/* byte-wise copy/fill: no unaligned halfword/word accesses */
static void eth_copy(u8 *d, const u8 *s, int n)
{
	volatile u8 *dd = d;

	while (n-- > 0)
		*dd++ = *s++;
}

static void eth_fill(u8 *d, u8 v, int n)
{
	volatile u8 *dd = d;

	while (n-- > 0)
		*dd++ = v;
}

/* one's-complement checksum over a byte range */
static u16 inet_csum(const u8 *p, int len)
{
	u32 sum = 0;
	int i;

	for (i = 0; i + 1 < len; i += 2)
		sum += ((u32)p[i] << 8) | (u32)p[i + 1];
	if (len & 1)
		sum += (u32)p[len - 1] << 8;
	while (sum >> 16)
		sum = (sum & 0xFFFFU) + (sum >> 16);
	return (u16)(~sum & 0xFFFFU);
}

/* put one frame on the wire and wait for the DMA to hand the BD back */
static int eth_send(u8 *frame, u32 len)
{
	XEmacPs_Bd *bd = NULL;
	int i;

	if (len < 60U) {                       /* minimum Ethernet frame */
		for (i = (int)len; i < 60; i++)
			frame[i] = 0;
		len = 60;
	}
	Xil_DCacheFlushRange((UINTPTR)frame, len);
	if (XEmacPs_BdRingAlloc(&Emac.TxBdRing, 1, &bd) != XST_SUCCESS) {
		TxFail++;
		return -1;
	}
	XEmacPs_BdSetAddressTx(bd, (UINTPTR)frame);
	XEmacPs_BdSetLength(bd, len);
	XEmacPs_BdSetLast(bd);
	/* USED=1 means "software owns this BD, do not transmit"; the DMA only
	 * picks a BD up once software has CLEARED the used bit (see
	 * xemacps_bd.h: "Software clears this bit to enable the buffer to be
	 * read by the hardware").  BdRingAlloc leaves the bit set, so this
	 * call is mandatory - without it the TX DMA simply idles and every
	 * send times out. */
	XEmacPs_BdClearTxUsed(bd);
	Xil_DCacheFlushRange((UINTPTR)TxBdStore, sizeof(TxBdStore));
	XEmacPs_BdRingToHw(&Emac.TxBdRing, 1, bd);
	XEmacPs_Transmit(&Emac);

	for (i = 0; i < 300000; i++) {
		if (XEmacPs_BdRingFromHwTx(&Emac.TxBdRing, 1, &bd) != 0U) {
			XEmacPs_BdRingFree(&Emac.TxBdRing, 1, bd);
			TxDone++;
			return 0;
		}
	}
	TxFail++;
	return -1;
}

/* reply to ARP requests for our IP and to ICMP echo requests */
static void eth_handle_rx(u8 *f, u32 len)
{
	u8 *r = TxFrame;
	int i;

	if (len < 42U)
		return;
	if (RxFrames <= 8U)
		xil_printf("  rx%u: type=%02X%02X len=%u\r\n",
			   RxFrames, f[12], f[13], (unsigned)len);

	/* ---- ARP (0x0806): reply to "who has BOARD_IP" ---- */
	if (f[12] == 0x08U && f[13] == 0x06U &&
	    f[20] == 0x00U && f[21] == 0x01U &&
	    f[38] == BOARD_IP0 && f[39] == BOARD_IP1 &&
	    f[40] == BOARD_IP2 && f[41] == BOARD_IP3) {
		eth_copy(&r[0], &f[6], 6);          /* dst = requester */
		eth_copy(&r[6], MyMac, 6);          /* src = us */
		r[12] = 0x08U; r[13] = 0x06U;
		r[14] = 0x00U; r[15] = 0x01U;       /* ethernet/IPv4 */
		r[16] = 0x08U; r[17] = 0x00U;       /* hw 6 / proto 4 */
		r[18] = 6U;    r[19] = 4U;
		r[20] = 0x00U; r[21] = 0x02U;       /* ARP reply */
		eth_copy(&r[22], MyMac, 6);         /* sender MAC */
		r[28] = BOARD_IP0; r[29] = BOARD_IP1;
		r[30] = BOARD_IP2; r[31] = BOARD_IP3;
		eth_copy(&r[32], &f[22], 6);        /* target MAC */
		eth_copy(&r[38], &f[28], 4);        /* target IP */
		/* pad to the 60-byte Ethernet minimum: the GEM never completes
		 * a 42-byte TX BD (TXSR stays 0 and the driver times out), so the
		 * ARP reply is lost while longer ICMP replies go out fine. */
		eth_fill(&r[42], 0, 18);
		xil_printf("  ARP for us -> reply\r\n");
		if (eth_send(r, 60) == 0) {
			ArpReplies++;
			xil_printf("  ARP reply sent\r\n");
		} else {
			xil_printf("  ARP reply TX TIMEOUT\r\n");
		}
		return;
	}

	/* ---- IPv4 + ICMP echo request ---- */
	if (f[12] == 0x08U && f[13] == 0x00U && f[23] == 1U && f[34] == 8U) {
		u32 iplen = ((u32)f[16] << 8) | (u32)f[17];
		u16 c;

		if (iplen < 20U || (14U + iplen) > ETH_FRAME_MAX)
			return;
		eth_copy(r, f, (int)(14U + iplen));

		eth_copy(&r[0], &f[6], 6);          /* dst = requester MAC */
		eth_copy(&r[6], MyMac, 6);          /* src = us */
		eth_copy(&r[26], &f[30], 4);        /* new src IP */
		eth_copy(&r[30], &f[26], 4);        /* new dst IP */
		r[34] = 0U;                         /* echo reply */

		r[24] = 0U; r[25] = 0U;
		c = inet_csum(&r[14], 20);
		r[24] = (u8)(c >> 8); r[25] = (u8)c;

		r[36] = 0U; r[37] = 0U;
		c = inet_csum(&r[34], (int)(iplen - 20U));
		r[36] = (u8)(c >> 8); r[37] = (u8)c;

		if (eth_send(r, 14U + iplen) == 0)
			IcmpReplies++;
	}
	(void)i;
}

/* drain the RX ring, answer anything interesting, hand the BDs back */
static void eth_net_poll(void)
{
	XEmacPs_Bd *bd = NULL, *cur;
	u32 n, i;

	if (!EthMacUp)
		return;

	n = XEmacPs_BdRingFromHwRx(&Emac.RxBdRing, ETH_BD_NUM, &bd);
	if (n == 0U)
		return;

	cur = bd;
	for (i = 0; i < n; i++) {
		u32 len = XEmacPs_BdGetLength(cur);
		int idx = (int)(((UINTPTR)cur - (UINTPTR)RxBdStore) /
				(UINTPTR)sizeof(XEmacPs_Bd));

		if (idx >= 0 && idx < ETH_BD_NUM && len >= 60U && len <= ETH_FRAME_MAX) {
			Xil_DCacheInvalidateRange((UINTPTR)RxFrame[idx], len);
			RxFrames++;
			eth_handle_rx(RxFrame[idx], len);
		} else {
			RxDropped++;
		}
		cur = XEmacPs_BdRingNext(&Emac.RxBdRing, cur);
	}

	XEmacPs_BdRingFree(&Emac.RxBdRing, n, bd);
	if (XEmacPs_BdRingAlloc(&Emac.RxBdRing, n, &bd) == XST_SUCCESS) {
		cur = bd;
		for (i = 0; i < n; i++) {
			int idx = (int)(((UINTPTR)cur - (UINTPTR)RxBdStore) /
					(UINTPTR)sizeof(XEmacPs_Bd));
			XEmacPs_BdSetAddressRx(cur, (UINTPTR)&RxFrame[idx][0]);
			XEmacPs_BdClearRxNew(cur);
			cur = XEmacPs_BdRingNext(&Emac.RxBdRing, cur);
		}
		Xil_DCacheFlushRange((UINTPTR)RxBdStore, sizeof(RxBdStore));
		XEmacPs_BdRingToHw(&Emac.RxBdRing, n, bd);
	}
}


/* RTL8211E internal RGMII delays - required by the board's pcw.dtsi setting
 * "phy-mode = rgmii-id": the PHY must add both the TX and the RX 2 ns delay,
 * otherwise the MAC samples RX data on the wrong RGMII edge and every frame
 * is mangled.  Same sequence Linux's rtl8211e_config_init() uses:
 *   page 7 -> sub page 0xa4 -> reg 0x1c bits [13]ctrl [12]tx [11]rx.
 */
static void rtl8211e_rgmii_id(int phy)
{
	u16 v = 0;
	u16 page;

	(void)XEmacPs_PhyRead(&Emac, (u32)phy, 0x1F, &page);
	(void)XEmacPs_PhyWrite(&Emac, (u32)phy, 0x1F, 0x0007);
	(void)XEmacPs_PhyWrite(&Emac, (u32)phy, 0x1E, 0x00A4);
	if (XEmacPs_PhyRead(&Emac, (u32)phy, 0x1C, &v) == XST_SUCCESS) {
		v = (u16)((v & ~0x3800U) | 0x3800U);   /* ctrl + TXDLY + RXDLY */
		(void)XEmacPs_PhyWrite(&Emac, (u32)phy, 0x1C, v);
		xil_printf("  phy rgmii-id delays -> reg1c=0x%04X\r\n", v);
	}
	(void)XEmacPs_PhyWrite(&Emac, (u32)phy, 0x1E, 0x0000);
	(void)XEmacPs_PhyWrite(&Emac, (u32)phy, 0x1F, page & 0x0007U);
}

static int eth_mac_init(void)
{
	XEmacPs_Bd *rxBd = NULL;
	LONG st;
	int i;

	xil_printf("  e1 mac/opts...\r\n");
	XEmacPs_SetMacAddress(&Emac, (void *)MyMac, 1);
	XEmacPs_SetOperatingSpeed(&Emac, EthLinkSpeed ? EthLinkSpeed : 100U);

	xil_printf("  e2 bd rings...\r\n");
	st = XEmacPs_BdRingCreate(&Emac.TxBdRing, (UINTPTR)TxBdStore,
				  (UINTPTR)TxBdStore, XEMACPS_BD_ALIGNMENT, ETH_BD_NUM);
	if (st != XST_SUCCESS) {
		xil_printf("  tx BD ring create FAIL (%d)\r\n", (int)st);
		return -1;
	}
	st = XEmacPs_BdRingCreate(&Emac.RxBdRing, (UINTPTR)RxBdStore,
				  (UINTPTR)RxBdStore, XEMACPS_BD_ALIGNMENT, ETH_BD_NUM);
	if (st != XST_SUCCESS) {
		xil_printf("  rx BD ring create FAIL (%d)\r\n", (int)st);
		return -1;
	}

	st = XEmacPs_BdRingAlloc(&Emac.RxBdRing, ETH_BD_NUM, &rxBd);
	if (st != XST_SUCCESS) {
		xil_printf("  rx BD alloc FAIL (%d)\r\n", (int)st);
		return -1;
	}
	for (i = 0; i < ETH_BD_NUM; i++) {
		XEmacPs_BdSetAddressRx(rxBd + i, (UINTPTR)&RxFrame[i][0]);
		XEmacPs_BdClearRxNew(rxBd + i);
	}
	Xil_DCacheFlushRange((UINTPTR)RxBdStore, sizeof(RxBdStore));
	XEmacPs_BdRingToHw(&Emac.RxBdRing, ETH_BD_NUM, rxBd);

	xil_printf("  e3 qbase + enable...\r\n");
	{
		u32 nw = XEmacPs_ReadReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET);

		/* queue base registers are only writable while the matching
		 * direction is disabled */
		XEmacPs_WriteReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET,
				 nw & ~(XEMACPS_NWCTRL_RXEN_MASK |
					XEMACPS_NWCTRL_TXEN_MASK));
		XEmacPs_WriteReg(GEM_BASE, XEMACPS_RXQBASE_OFFSET, (UINTPTR)RxBdStore);
		XEmacPs_WriteReg(GEM_BASE, XEMACPS_TXQBASE_OFFSET, (UINTPTR)TxBdStore);

		XEmacPs_SetOptions(&Emac, XEMACPS_TRANSMITTER_ENABLE_OPTION |
				  XEMACPS_RECEIVER_ENABLE_OPTION |
				  XEMACPS_PROMISC_OPTION);

		nw = XEmacPs_ReadReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET);
		xil_printf("  m6 NWCTRL=0x%08X RXQBASE=0x%08X TXQBASE=0x%08X\r\n",
			   (unsigned)nw,
			   (unsigned)XEmacPs_ReadReg(GEM_BASE, XEMACPS_RXQBASE_OFFSET),
			   (unsigned)XEmacPs_ReadReg(GEM_BASE, XEMACPS_TXQBASE_OFFSET));
	}
	/* documented start path: clears status, enables TX/RX from Options and
	 * (for GEM v2) reprograms the queue bases */
	XEmacPs_Start(&Emac);
	xil_printf("  e4 mac up (NWCTRL=0x%08X)\r\n",
		   (unsigned)XEmacPs_ReadReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET));
	EthMacUp = 1;
	return 0;
}


/* ---- GEM transmit-engine liveness probe -------------------------------
 * The MAC's register block and MDIO answer, but neither TX nor RX (nor the
 * MAC-internal loopback) ever touches a BD, which means the MAC's own clock
 * domain is not running.  The only knob left in that path is GEM0_CLK_CTRL,
 * so sweep the divider field and see whether the transmit DMA wakes up.
 */
static void gem_tx_probe(const char *tag)
{
	volatile int i;
	u32 w1;

	XEmacPs_WriteReg(GEM_BASE, XEMACPS_TXSR_OFFSET, 0xFFFFFFFFU);
	XEmacPs_BdWrite(&TxBdStore[0], XEMACPS_BD_ADDR_OFFSET, (UINTPTR)TxFrame);
	/* used=0 (hand to hardware), LAST=0x8000, len=60 */
	XEmacPs_BdWrite(&TxBdStore[0], XEMACPS_BD_STAT_OFFSET, 0x0000803CU);
	XEmacPs_WriteReg(GEM_BASE, XEMACPS_TXQBASE_OFFSET, (UINTPTR)TxBdStore);
	XEmacPs_WriteReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET,
			 XEmacPs_ReadReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET) |
			 XEMACPS_NWCTRL_STARTTX_MASK);
	for (i = 0; i < 20000; i++)
		;
	w1 = XEmacPs_BdRead(&TxBdStore[0], XEMACPS_BD_STAT_OFFSET);
	xil_printf("  %s: TXBD=0x%08X TXSR=0x%08X %s\r\n", tag, (unsigned)w1,
		   (unsigned)XEmacPs_ReadReg(GEM_BASE, XEMACPS_TXSR_OFFSET),
		   (w1 & 0x80000000U) ? "DMA-TOUCHED (hw set used)" : "dma idle");
}

static void gem_clk_probe(void)
{
	static const u32 vals[] = {
		0x00100801U,   /* what ps7_init programs (IO PLL / 8)   */
		0x00100803U,   /* /4 variant used by many Zynq designs  */
		0x00100800U,   /* clock inactive                         */
		0x00100601U,   /* /6                                     */
		0x00100A01U,   /* /10                                    */
		0x00100C01U    /* /12                                    */
	};
	char tag[16];
	int k;

	Xil_Out32(SLCR_UNLOCK_REG, 0xDF0DU);
	xil_printf("  gem0_clk_ctl=%08X rclk=%08X aper=%08X\r\n",
		   (unsigned)Xil_In32(SLCR_GEM0_CLK),
		   (unsigned)Xil_In32(SLCR_GEM0_RCLK),
		   (unsigned)Xil_In32(SLCR_CLK_ACT));
	Xil_Out32(SLCR_LOCK_REG, 0x767BU);

	for (k = 0; k < (int)(sizeof(vals) / sizeof(vals[0])); k++) {
		Xil_Out32(SLCR_UNLOCK_REG, 0xDF0DU);
		Xil_Out32(SLCR_GEM0_CLK, vals[k]);
		Xil_Out32(SLCR_LOCK_REG, 0x767BU);
		{
			volatile int d;
			for (d = 0; d < 100000; d++)
				;
		}
		(void)snprintf(tag, sizeof(tag), "clk=%08X", (unsigned)vals[k]);
		gem_tx_probe(tag);
	}

	/* restore the ps7_init value */
	Xil_Out32(SLCR_UNLOCK_REG, 0xDF0DU);
	Xil_Out32(SLCR_GEM0_CLK, 0x00100801U);
	Xil_Out32(SLCR_LOCK_REG, 0x767BU);
}

static void test_eth_packets(void)
{
	int i;

	xil_printf("  net: MAC %02X:%02X:%02X:%02X:%02X:%02X  IP %u.%u.%u.%u\r\n",
		   MyMac[0], MyMac[1], MyMac[2], MyMac[3], MyMac[4], MyMac[5],
		   BOARD_IP0, BOARD_IP1, BOARD_IP2, BOARD_IP3);
	/* gratuitous ARP: announces our IP/MAC to the segment and proves the
	 * TX path in one shot (the PC caches it and can ping us directly) */
	{
		u8 *a = TxFrame;
		int k;

		xil_printf("  e5 build arp (a=%08X)\r\n", (unsigned)(UINTPTR)a);
		for (k = 0; k < 3; k++) {
			eth_fill(a, 0, 64);
			eth_fill(&a[0], 0xFF, 6);            /* broadcast */
			eth_copy(&a[6], MyMac, 6);
			a[12] = 0x08; a[13] = 0x06;
			a[14] = 0x00; a[15] = 0x01;
			a[16] = 0x08; a[17] = 0x00;
			a[18] = 6;    a[19] = 4;
			a[20] = 0x00; a[21] = 0x01;        /* ARP request */
			eth_copy(&a[22], MyMac, 6);
			a[28] = BOARD_IP0; a[29] = BOARD_IP1;
			a[30] = BOARD_IP2; a[31] = BOARD_IP3;
			a[38] = BOARD_IP0; a[39] = BOARD_IP1;
			a[40] = BOARD_IP2; a[41] = BOARD_IP3;
			xil_printf("  gratuitous ARP %d: tx %s\r\n", k + 1,
				   (eth_send(a, 60) == 0) ? "ok" : "TIMEOUT");
			usleep(200000);
		}
	}

	xil_printf("  answering ARP + ICMP, polling 8 s ...\r\n");

	for (i = 0; i < 80; i++) {
		eth_net_poll();
		usleep(100000);
	}
	xil_printf("  rx=%u frames, arp replies=%u, icmp replies=%u\r\n",
		   RxFrames, ArpReplies, IcmpReplies);
	xil_printf("  still polling inside the menu loop - ping it now\r\n");
}

static void test_eth(void)
{
	static const u32 divs[7] = { MDC_DIV_32, MDC_DIV_64, MDC_DIV_48,
				     MDC_DIV_96, MDC_DIV_128, MDC_DIV_16,
				     MDC_DIV_8 };
	int di, addr, phy_addr = -1, i, link = 0;
	u16 id1 = 0, id2 = 0, val = 0, bmsr2 = 0, sts = 0;
	static const char *const spd[4] = { "10", "100", "1000", "?" };

	xil_printf("\r\n[7] Ethernet RTL8211E (GEM RGMII MIO16-27, MDIO MIO52/53)\r\n");

	/* the MDC divisor depends on the GEM PCLK (IO PLL): probe a few
	 * divisors and look for a PHY that answers with a sane ID1 */
	for (di = 0; di < 7 && phy_addr < 0; di++) {
		XEmacPs_SetMdioDivisor(&Emac, divs[di]);
		for (addr = 0; addr < 32; addr++) {
			if (XEmacPs_PhyRead(&Emac, (u32)addr, PHY_REG_ID1, &val)
			    == XST_SUCCESS) {
				if (val != 0xFFFFU && val != 0x0000U &&
				    XEmacPs_PhyRead(&Emac, (u32)addr,
						    PHY_REG_ID2, &id2)
				    == XST_SUCCESS) {
					id1 = val;
					phy_addr = addr;
					break;
				}
			}
		}
	}
	if (phy_addr < 0) {
		xil_printf("  no PHY answered on MDIO (check cable/power)\r\n");
		return;
	}
	xil_printf("  PHY @ addr %d: ID1=0x%04X ID2=0x%04X", phy_addr, id1, id2);
	if (id1 == 0x001CU) {
		xil_printf(" (Realtek)");
		if (id2 == 0xC916U || id2 == 0xC915U)
			xil_printf(" RTL8211E");
	}
	xil_printf("\r\n");

	/* --- link status: BMSR bit2 is latch-low (a single read can report a
	 * stale DOWN), the live indication is PHYSTS bit10.  Just poll ~10 s
	 * and let autoneg finish; restarting AN here would drop a good link. */
	for (i = 0; i < 100; i++) {
		XEmacPs_PhyRead(&Emac, (u32)phy_addr, PHY_REG_BMSR, &val);
		usleep(2000);
		XEmacPs_PhyRead(&Emac, (u32)phy_addr, PHY_REG_BMSR, &bmsr2);
		XEmacPs_PhyRead(&Emac, (u32)phy_addr, PHY_REG_PHYSTS, &sts);
		if ((bmsr2 & PHY_BMSR_LINK) && (sts & 0x0400U))
			break;
		usleep(100000);
	}
	link = ((bmsr2 & PHY_BMSR_LINK) != 0) || ((sts & 0x0400U) != 0);
	EthLinkSpeed = (u16)((sts & 3U) == 0U ? 10U :
			     ((sts & 3U) == 1U ? 100U : 1000U));
	xil_printf("  BMSR=0x%04X PHYSTS=0x%04X: link %s, %s Mbps %s-duplex\r\n",
		   bmsr2, sts, link ? "UP" : "DOWN", spd[sts & 3U],
		   (sts & 0x2000U) ? "full" : "half");

	if (XEmacPs_PhyRead(&Emac, (u32)phy_addr, 0x04, &val) == XST_SUCCESS)
		xil_printf("  ANAR (reg4)  = 0x%04X (10/100 caps)\r\n", val);
	if (XEmacPs_PhyRead(&Emac, (u32)phy_addr, 0x09, &val) == XST_SUCCESS)
		xil_printf("  1000BASE-T ctrl (reg9) = 0x%04X\r\n", val);
	if (XEmacPs_PhyRead(&Emac, (u32)phy_addr, 0x0A, &val) == XST_SUCCESS)
		xil_printf("  1000BASE-T stat (reg10)= 0x%04X\r\n", val);

	if (!link) {
		xil_printf("  link still down after 10 s - check cable/partner\r\n");
		return;
	}

	/* --- MAC layer: bring the GEM up and answer ping --- */
#if ETH_PACKET_TEST
	if (EthMacUp) {
		eth_net_poll();
		return;
	}
	rtl8211e_rgmii_id(phy_addr);

	if (eth_mac_init() == 0) {
		gem_clk_probe();
		test_eth_packets();
	}
	else
		xil_printf("  MAC init failed - packet test skipped\r\n");
#endif
}

/* ---------------- [8] QSPI flash ---------------- */
static void test_qspi(void)
{
	u8 tx[8], rx[8];
	int i, Status;

	xil_printf("\r\n[8] QSPI flash W25Q256FV (MIO1-6, base 0x%08X)\r\n",
		   (unsigned)QSPI_BASE);

	XQspiPs_SetOptions(&Qspi, XQSPIPS_MANUAL_START_OPTION |
			   XQSPIPS_FORCE_SSELECT_OPTION);
	XQspiPs_SetClkPrescaler(&Qspi, XQSPIPS_CLK_PRESCALE_8);

	/* JEDEC ID: cmd 0x9F + 3 dummy bytes */
	memset(tx, 0, sizeof(tx));
	memset(rx, 0, sizeof(rx));
	tx[0] = 0x9F;
	Status = XQspiPs_PolledTransfer(&Qspi, tx, rx, 4);
	if (Status != XST_SUCCESS) {
		xil_printf("  JEDEC read FAILED (0x%X)\r\n", Status);
		return;
	}
	xil_printf("  JEDEC ID: 0x%02X 0x%02X 0x%02X", rx[1], rx[2], rx[3]);
	if (rx[1] == 0xEFU && rx[2] == 0x40U && rx[3] == 0x19U)
		xil_printf(" (Winbond W25Q256FV, 256Mbit)\r\n");
	else
		xil_printf(" (unexpected)\r\n");

	/* status register 1 */
	memset(tx, 0, sizeof(tx));
	memset(rx, 0, sizeof(rx));
	tx[0] = 0x05;
	Status = XQspiPs_PolledTransfer(&Qspi, tx, rx, 2);
	if (Status == XST_SUCCESS)
		xil_printf("  Status-1: 0x%02X (BUSY=%d WEL=%d QE=%d)\r\n",
			   rx[1], (rx[1] >> 0) & 1, (rx[1] >> 1) & 1,
			   (rx[1] >> 6) & 1);

	/* read 8 bytes from address 0 (cmd 0x03 + 24-bit address) */
	memset(tx, 0, sizeof(tx));
	memset(rx, 0, sizeof(rx));
	tx[0] = 0x03;
	tx[1] = 0x00;
	tx[2] = 0x00;
	tx[3] = 0x00;
	Status = XQspiPs_PolledTransfer(&Qspi, tx, rx, 8);
	if (Status == XST_SUCCESS) {
		xil_printf("  Data @0x000000:");
		for (i = 4; i < 8; i++)
			xil_printf(" %02X", rx[i]);
		xil_printf("\r\n");
	}
}

/* ---------------- [9] SD card ---------------- */
/* SDHCI-level access so a failure can be localised to a register, not a
 * driver return code.  Path: PS SD0 (MIO40-45, 1.8V bank1) -> TXS02612
 * (U21) level shifter/mux -> TF-01A socket (3.3V).  U21 SEL (pin 24) is
 * strapped low by R53 (4k7 to GND), so port B0 = the socket is always
 * selected.  No card-detect and no write-protect is wired to the PS
 * (XPAR_XSDPS_0_HAS_CD = HAS_WP = 0), so the slot reads "card inserted"
 * permanently - real presence is only visible via CMD responses.
 *
 * Every result is mirrored into g_slog, which lives in DRAM and can be
 * read over JTAG (mrd) even when the console is unusable. */
#define SLOG_MAX 4096
volatile u32  g_slog_len;
volatile u32  g_slog_done;
volatile char g_slog[SLOG_MAX];

static void sc(char c)
{
	u32 n = g_slog_len;
	if (n < (SLOG_MAX - 2U)) {
		g_slog[n] = c;
		g_slog_len = n + 1U;
		g_slog[g_slog_len] = 0;
	}
}
static void ss(const char *s) { while (*s) sc(*s++); }
static void sdec(u32 v)
{
	char b[12];
	int i = 0;
	if (v == 0U) { sc('0'); return; }
	while (v) { b[i++] = (char)('0' + (v % 10U)); v /= 10U; }
	while (i) sc(b[--i]);
}
static void shex(u32 v, int nd)
{
	static const char hx[] = "0123456789ABCDEF";
	int i;
	for (i = nd - 1; i >= 0; i--)
		sc(hx[(v >> (4 * i)) & 0xFU]);
}

#define SD_R32(o)    XSdPs_ReadReg(SD0_BASE, (o))
#define SD_W32(o,v)  XSdPs_WriteReg(SD0_BASE, (o), (v))
#define SD_R16(o)    XSdPs_ReadReg16(SD0_BASE, (o))
#define SD_W16(o,v)  XSdPs_WriteReg16(SD0_BASE, (o), (v))
#define SD_R8(o)     XSdPs_ReadReg8(SD0_BASE, (o))
#define SD_W8(o,v)   XSdPs_WriteReg8(SD0_BASE, (o), (v))

#define SD_CC_INT_CLK_EN     0x0001U
#define SD_CC_INT_CLK_STABLE 0x0002U
#define SD_CC_SD_CLK_EN      0x0004U
#define SD_CMD_COMPLETE      0x0001U

/* dump the registers that decide whether the controller and the card path
 * are alive; tag goes to the console, the numbers also go to the log */
static void sd_regs(const char *tag)
{
	u32 ps  = SD_R32(XSDPS_PRES_STATE_OFFSET);
	u32 ver = SD_R16(XSDPS_HOST_CTRL_VER_OFFSET);
	u32 cap = SD_R32(XSDPS_CAPS_OFFSET);
	u16 clk = SD_R16(XSDPS_CLK_CTRL_OFFSET);

	xil_printf("  [%s] ver=%04X caps=%08X ps=%08X pwr=%02X clk=%04X\r\n",
		   tag, (unsigned)ver, (unsigned)cap, (unsigned)ps,
		   (unsigned)SD_R8(XSDPS_POWER_CTRL_OFFSET), (unsigned)clk);
	xil_printf("  [%s] slcr(0xF8000150)=%08X aper(0xF800012C)=%08X\r\n",
		   tag, (unsigned)Xil_In32(0xF8000150U), (unsigned)Xil_In32(0xF800012CU));
	xil_printf("  [%s] card_in=%d cmd_line=%d dat_lines=%X err_int=%04X norm_intr=%04X\r\n",
		   tag, (int)!!(ps & XSDPS_PSR_CARD_INSRT_MASK),
		   (int)!!(ps & XSDPS_PSR_CMD_SG_LVL_MASK),
		   (unsigned)((ps & XSDPS_PSR_DAT30_SG_LVL_MASK) >> 20),
		   (unsigned)SD_R16(XSDPS_ERR_INTR_STS_OFFSET),
		   (unsigned)SD_R16(XSDPS_NORM_INTR_STS_OFFSET));

	ss(tag); ss(": ver="); shex(ver, 4); ss(" caps="); shex(cap, 8);
	ss(" ps="); shex(ps, 8); ss(" pwr="); shex(SD_R8(XSDPS_POWER_CTRL_OFFSET), 2);
	ss(" clk="); shex(clk, 4); ss(" slcr="); shex(Xil_In32(0xF8000150U), 8);
	ss(" aper="); shex(Xil_In32(0xF800012CU), 8); ss("\n");
}

/* 0 = CMD_COMPLETE, -1 = inhibit/timeout, -2 = error interrupt */
static int sdhci_cmd(int idx, u32 arg, u32 resp_sel, int chk, u32 *resp, u16 *err)
{
	u32 spins;
	u16 intr, e;

	for (spins = 0; spins < 200000U; spins++) {
		if ((SD_R32(XSDPS_PRES_STATE_OFFSET) & XSDPS_PSR_INHIBIT_CMD_MASK) == 0U)
			break;
	}
	if (spins >= 200000U) { if (err) *err = 0xFFFFU; return -1; }

	SD_W16(XSDPS_NORM_INTR_STS_OFFSET, 0xFFFFU);
	SD_W16(XSDPS_ERR_INTR_STS_OFFSET, 0xFFFFU);
	SD_W32(XSDPS_ARGMT_OFFSET, arg);
	SD_W16(XSDPS_CMD_OFFSET, (u16)((idx << 8) | resp_sel |
		(chk ? (XSDPS_CMD_CRC_CHK_EN_MASK | XSDPS_CMD_INX_CHK_EN_MASK) : 0U)));

	for (spins = 0; spins < 4000000U; spins++) {
		intr = SD_R16(XSDPS_NORM_INTR_STS_OFFSET);
		e = SD_R16(XSDPS_ERR_INTR_STS_OFFSET);
		if (e != 0U) { if (err) *err = e; return -2; }
		if (intr & SD_CMD_COMPLETE) {
			if (resp) {
				resp[0] = SD_R32(0x10U); resp[1] = SD_R32(0x14U);
				resp[2] = SD_R32(0x18U); resp[3] = SD_R32(0x1CU);
			}
			SD_W16(XSDPS_NORM_INTR_STS_OFFSET, SD_CMD_COMPLETE);
			if (err) *err = 0;
			return 0;
		}
	}
	if (err) *err = 0xFFFFU;   /* timeout */
	return -1;
}

/* one logged command: "<name> rc=<n> err=<hex> resp0=<hex>" */
static int sd_cmd_logged(const char *name, int idx, u32 arg, u32 resp_sel, int chk,
			 u32 *resp, u16 *err)
{
	int rc = sdhci_cmd(idx, arg, resp_sel, chk, resp, err);

	xil_printf("  %-22s: rc=%d err=%04X resp0=%08X\r\n", name, rc,
		   (unsigned)*err, (unsigned)(resp ? resp[0] : 0U));
	ss(name); ss(" rc="); sdec((u32)(rc + 3)); ss(" err="); shex(*err, 4);
	ss(" r0="); shex(resp ? resp[0] : 0U, 8); ss("\n");
	return rc;
}

/* Reset + power + 390 kHz clock on the SDHCI host.
 * pwr is the POWER_CONTROL value: 0x0E = 1.8V signaling, 0x0F = 3.3V.
 * Returns 0 on success, negative on failure. */
static int sd_host_init(u8 pwr)
{
	int i;
	u16 clk;

	SD_W8(XSDPS_SW_RST_OFFSET, 0x01U);
	for (i = 0; (i < 100000) && (SD_R8(XSDPS_SW_RST_OFFSET) != 0U); i++) { }
	if (SD_R8(XSDPS_SW_RST_OFFSET) != 0U) return -1;

	SD_W8(XSDPS_TIMEOUT_CTRL_OFFSET, 0x0EU);
	SD_W8(XSDPS_POWER_CTRL_OFFSET, pwr);
	usleep(2000);

	clk = (u16)(((256U / 2U) & 0xFFU) << 8);        /* 100 MHz / 256 -> 390 kHz */
	SD_W16(XSDPS_CLK_CTRL_OFFSET, (u16)(clk | SD_CC_INT_CLK_EN));
	for (i = 0; (i < 100000) &&
	     !(SD_R16(XSDPS_CLK_CTRL_OFFSET) & SD_CC_INT_CLK_STABLE); i++) { }
	if (!(SD_R16(XSDPS_CLK_CTRL_OFFSET) & SD_CC_INT_CLK_STABLE)) return -2;

	SD_W16(XSDPS_CLK_CTRL_OFFSET, (u16)(clk | SD_CC_INT_CLK_EN | SD_CC_SD_CLK_EN));
	usleep(2000);

	/* SDHCI gates the interrupt STATUS bits with these enable registers: with
	 * them at 0 a command that executes perfectly still never shows
	 * COMMAND_COMPLETE, which reads exactly like "the host is not clocking".
	 * SW_RST above clears them, so program them here, not before. */
	SD_W16(XSDPS_NORM_INTR_STS_EN_OFFSET, 0xFFFFU);
	SD_W16(XSDPS_ERR_INTR_STS_EN_OFFSET, 0xFFFFU);
	SD_W16(XSDPS_NORM_INTR_SIG_EN_OFFSET, 0x0000U);
	SD_W16(XSDPS_ERR_INTR_SIG_EN_OFFSET, 0x0000U);
	return 0;
}

static void test_sd(void)
{
	/* SD0 sits in MIO bank1 which this board runs at 1.8V (the TXS02612 shifts
	 * to 3.3V on the card side).  SDHCI's POWER_CONTROL voltage field must
	 * match the bank, otherwise the host stops clocking the card and every
	 * command hangs without CMD_COMPLETE.  Try 1.8V first, then 3.3V. */
	/* Bank500 = 3.3V, bank501 = 1.8V and the card side runs at 3.3V behind the
	 * TXS02612, so there is exactly one valid POWER_CONTROL value (0x0F) and one
	 * valid SLCR SDIO clock setting (the BSP already programs it).  No more
	 * enumeration - it only confused the earlier runs. */
	static const u8 pwr_try[1] = { 0x0FU };
	static const u32 clk_try[1] = { 0x00000A01U };
	int rc, step_failed = 0, hi, pi, ci, clk_ok = -1, pwr_ok = -1;
	u32 resp[4], ocr = 0U, rca = 0U;
	u16 err = 0U;
	int i;

	for (i = 0; i < 4; i++) resp[i] = 0U;

	g_boot = 0x20U;
	g_slog_len = 0U;
	g_slog_done = 0U;
	ss("SD0 test: MIO40-45 -> TXS02612(U21,SEL strapped low) -> TF-01A\n");
	xil_printf("\r\n[9] SD card (SD0 @0x%08X, MIO40-45 -> TXS02612 -> microSD)\r\n",
		   (unsigned)SD0_BASE);

	sd_regs("pre");

	/* Try the BSP driver first.  It sequences the controller the way Xilinx
	 * intends (voltage, SLCR clock, 4-bit, timeouts) and returns an error
	 * instead of spinning when no card answers, so it is both the most likely
	 * to work and a cheap probe: if this succeeds, everything below is only
	 * needed for diagnostics. */
	rc = XSdPs_CardInitialize(&Sd);
	xil_printf("  BSP XSdPs_CardInitialize = 0x%X (%s)\r\n", rc,
		   (rc == XST_SUCCESS) ? "OK" : "FAIL");
	ss("driver init rc="); sdec((u32)rc); ss("\n");
	if (rc == XST_SUCCESS) {
		xil_printf("  card OK: type=%d, %s, RCA=0x%04X\r\n", Sd.CardType,
			   Sd.HCS ? "SDHC/SDXC" : "SDSC", Sd.RelCardAddr);
		sd_regs("post-drv");
		ss("RESULT: SD OK via BSP driver\n");
		g_slog_done = 1U;
		return;
	}
	xil_printf("  -> driver failed, falling back to raw SDHCI probing\r\n");

	/* --- find a working (SLCR clock source, signaling voltage) pair ---
	 * CMD0 needs no card response: if the host completes it, its SD clock is
	 * genuinely running.  Enumerate the plausible SLCR SDIO_CLK_CTRL layouts
	 * (the BSP header does not document the field split) so one boot tells us
	 * which one produces a live clock. */
	for (ci = 0; (ci < 1) && (pwr_ok < 0); ci++) {
		Xil_Out32(0xF8000150U, clk_try[ci]);
		xil_printf("  SLCR SDIO_CLK_CTRL=0x%08X:\r\n", (unsigned)clk_try[ci]);
		for (pi = 0; pi < 1; pi++) {
			hi = sd_host_init(pwr_try[pi]);
			xil_printf("    power=0x%02X (%s): host_init=%d pres=%08X clk=%04X\r\n",
				   (unsigned)pwr_try[pi], (pwr_try[pi] == 0x0EU) ? "1.8V" : "3.3V",
				   hi, (unsigned)SD_R32(XSDPS_PRES_STATE_OFFSET),
				   (unsigned)SD_R16(XSDPS_CLK_CTRL_OFFSET));
			if (hi != 0) continue;

			rc = sdhci_cmd(0, 0U, XSDPS_CMD_RESP_NONE_MASK, 0, NULL, &err);
			xil_printf("      CMD0 rc=%d (0 = host clocks the bus)\r\n", rc);
			ss("clk="); shex(clk_try[ci], 8); ss(" pwr="); shex(pwr_try[pi], 2);
			ss(" cmd0="); sdec((u32)(rc == 0 ? 1 : 0)); ss("\n");
			if (rc == 0) { clk_ok = ci; pwr_ok = pi; break; }
		}
	}

	if (pwr_ok >= 0) {
		rc = sd_cmd_logged("CMD8 SEND_IF_COND", 8, 0x1AAU,
				   XSDPS_CMD_RESP_L48_MASK, 1, resp, &err);
		if ((rc != 0) || ((resp[0] & 0xFFFU) != 0x1AAU)) {
			xil_printf("  CMD8 rc=%d resp0=%08X (host clocks, no card answer)\r\n",
				   rc, (unsigned)resp[0]);
			pwr_ok = -1;
		}
	}
	if (pwr_ok < 0) {
		goto no_card;
	}

no_card:
	if (pwr_ok < 0) {
		sd_regs("post");
		xil_printf("  -> CMD0 never completed for any clock/voltage pair\r\n");
		xil_printf("     (host SD clock is dead: check SLCR 0xF8000150 and MIO40)\r\n");
		ss("NO CARD: CMD0 never completed on any clock/voltage combo\n");
		step_failed = 1;
		goto driver_check;
	}
	xil_printf("  card answered: clk_ctrl=0x%08X power=0x%02X (%s)\r\n",
		   (unsigned)clk_try[clk_ok], (unsigned)pwr_try[pwr_ok],
		   (pwr_try[pwr_ok] == 0x0EU) ? "1.8V" : "3.3V");
	ss("CMD8 pattern echoed: card present\n");

	/* --- ACMD41: OCR negotiation, bit31 = ready --- */
	for (i = 0; i < 40; i++) {
		rc = sdhci_cmd(55, 0U, XSDPS_CMD_RESP_L48_MASK, 1, resp, &err);
		if (rc != 0) break;
		rc = sdhci_cmd(41, 0x40FF8000U, XSDPS_CMD_RESP_L48_MASK, 0, resp, &err);
		if (rc != 0) break;
		ocr = resp[0];
		if (ocr & XSDPS_RESPOCR_READY) break;
		usleep(20000);
	}
	ss("ACMD41 rc="); sdec((u32)(rc + 3)); ss(" err="); shex(err, 4);
	ss(" ocr="); shex(ocr, 8); ss("\n");
	if (!(ocr & XSDPS_RESPOCR_READY)) {
		xil_printf("  ACMD41 rc=%d err=%04X ocr=%08X: card never became ready\r\n",
			   rc, (unsigned)err, (unsigned)ocr);
		ss("FAIL: ACMD41 never became ready\n");
		step_failed = 1;
		goto driver_check;
	}

	/* --- CID / RCA / CSD / select --- */
	rc = sd_cmd_logged("CMD2 ALL_SEND_CID", 2, 0U, XSDPS_CMD_RESP_L136_MASK, 1, resp, &err);
	if (rc != 0) { step_failed = 1; goto driver_check; }

	rc = sd_cmd_logged("CMD3 SEND_RELATIVE_ADDR", 3, 0U, XSDPS_CMD_RESP_L48_MASK, 1, resp, &err);
	rca = (rc == 0) ? (resp[0] >> 16) : 0U;
	if (rc != 0 || rca == 0U) { step_failed = 1; goto driver_check; }

	rc = sd_cmd_logged("CMD9 SEND_CSD", 9, rca << 16, XSDPS_CMD_RESP_L136_MASK, 1, resp, &err);
	if (rc != 0) { step_failed = 1; goto driver_check; }

	rc = sd_cmd_logged("CMD7 SELECT_CARD", 7, rca << 16,
			   XSDPS_CMD_RESP_L48_BSY_CHK_MASK, 1, resp, &err);
	ss("card in Transfer state, RCA="); shex(rca, 4); ss("\n");

driver_check:
	if (step_failed) {
		/* Do not run the BSP driver here: with no card in the slot it spins
		 * in XSdPs_CheckBusIdle and the menu never becomes reachable. */
		xil_printf("  -> driver init skipped (no card / no response)\r\n");
		ss("raw bring-up incomplete -> driver init skipped\n");
		g_slog_done = 1U;
		return;
	}

	/* --- BSP driver: block size, bus width, 25 MHz, real transfers --- */
	rc = XSdPs_CardInitialize(&Sd);
	ss("XSdPs_CardInitialize rc="); sdec((u32)rc); ss("\n");
	sd_regs("post-drv");
	if (rc == XST_SUCCESS) {
		xil_printf("  card OK: type=%d, %s, RCA=0x%04X\r\n", Sd.CardType,
			   Sd.HCS ? "SDHC/SDXC" : "SDSC", Sd.RelCardAddr);
		ss("RESULT: SD OK type="); sdec((u32)Sd.CardType);
		ss(" hcs="); sdec((u32)Sd.HCS); ss("\n");
	} else {
		xil_printf("  XSdPs_CardInitialize = 0x%X (FAIL)\r\n", rc);
		ss("RESULT: driver init FAILED\n");
	}
	g_slog_done = 1U;
}

/* ---------------- [a] USB ---------------- */
/* ---------------- [a] USB (ULPI host) ----------------
 *
 * The ULPI viewport bit layout is easy to get wrong and nothing works until all
 * three details are right (xusbps_hw.h + U-Boot drivers/usb/ulpi/ulpi-viewport.c):
 *   [7:0]  DATWR  - write data
 *   [15:8] DATRD  - read data            (NOT the same field!)
 *   [23:16] ADDR  [26:24] PORT
 *   [27] SS  = PHY synchronous state, 0 means the PHY needs a wakeup
 *   [29] RWCTRL = 1 means WRITE          (1 is not "read")
 *   [30] RUN
 *   [31] WU  = wakeup request
 * Every request starts with the wakeup handshake: if SS is clear, write WU and
 * wait for WU to drop.  Without it a suspended PHY never answers, and writes
 * land in the wrong field (a 0x00 in Function Control clears SuspendM and
 * suspends the PHY - which is exactly how the 60 MHz CLKOUT got killed once).
 */
#define VP_SS   0x08000000U
#define VP_RW   0x20000000U
#define VP_RUN  0x40000000U
#define VP_WU   0x80000000U

static u32 usb_vp(void) { return XUsbPs_ReadReg(USB0_BASE, XUSBPS_ULPIVIEW_OFFSET); }

static int usb_vp_wait(u32 mask)
{
	int i;

	for (i = 0; i < 20000; i++)
		if ((usb_vp() & mask) == 0U) return 0;
	return -1;
}

static int usb_ulpi_wakeup(void)
{
	if (usb_vp() & VP_SS) return 0;          /* already awake */
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_ULPIVIEW_OFFSET, VP_WU);
	return usb_vp_wait(VP_WU);
}

static int usb_ulpi_write(u8 addr, u8 data)
{
	if (usb_ulpi_wakeup() != 0) return -2;
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_ULPIVIEW_OFFSET,
			VP_RUN | VP_RW | ((u32)addr << 16) | (u32)data);
	return usb_vp_wait(VP_RUN);
}

static int usb_ulpi_read(u8 addr, u8 *val)
{
	if (usb_ulpi_wakeup() != 0) return -2;
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_ULPIVIEW_OFFSET,
			VP_RUN | ((u32)addr << 16));
	if (usb_vp_wait(VP_RUN) != 0) return -1;
	if (val) *val = (u8)((usb_vp() >> 8) & 0xFFU);
	return 0;
}

/* Vendor/product ID + scratch integrity, as ulpi_init() does */
static int usb_ulpi_identify(void)
{
	u8 id[4] = { 0, 0, 0, 0 }, rb = 0;
	int i, rc;

	for (i = 0; i < 4; i++) {
		rc = usb_ulpi_read((u8)i, &id[i]);
		if (rc != 0) {
			xil_printf("  ULPI read of reg 0x%02X failed (%d)\r\n", i, rc);
			return rc;
		}
	}
	xil_printf("  ULPI ID: vendor=0x%02X%02X product=0x%02X%02X (expect 0x0424/0x0004)\r\n",
		   id[1], id[0], id[3], id[2]);

	if (usb_ulpi_write(0x16, 0x55) || usb_ulpi_read(0x16, &rb) || rb != 0x55) {
		xil_printf("  scratch write 0x55 -> read 0x%02X (ULPI data path bad)\r\n", rb);
		return -1;
	}
	if (usb_ulpi_write(0x16, 0xAA) || usb_ulpi_read(0x16, &rb) || rb != 0xAA) {
		xil_printf("  scratch write 0xAA -> read 0x%02X (ULPI data path bad)\r\n", rb);
		return -1;
	}
	xil_printf("  scratch 0x55/0xAA round-trip OK\r\n");
	return 0;
}

static void test_usb(void)
{
	u32 cmd, psc;
	int i, done = 0, rc;
	u8 rb = 0;

	xil_printf("\r\n[a] USB0 host (USB3320 ULPI, MIO28-39, reset on MIO46)\r\n");

	/* PHY reset pulse (RESETB active low), then let the PLL lock */
	XGpioPs_SetDirectionPin(&GpioPs, USB_RST_PIN, 0u);
	XGpioPs_SetOutputEnablePin(&GpioPs, USB_RST_PIN, 1u);
	XGpioPs_WritePin(&GpioPs, USB_RST_PIN, 0u);
	usleep(3000);
	XGpioPs_WritePin(&GpioPs, USB_RST_PIN, 1u);
	usleep(30000);
	xil_printf("  USB3320 RESETB pulsed, PLL settle 30 ms\r\n");

	/* controller reset, leave it idle while the PHY is programmed (U-Boot order) */
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_CMD_OFFSET, XUSBPS_CMD_RST_MASK);
	for (i = 0; i < 200000; i++) {
		cmd = XUsbPs_ReadReg(USB0_BASE, XUSBPS_CMD_OFFSET);
		if ((cmd & XUSBPS_CMD_RST_MASK) == 0U) { done = 1; break; }
	}
	xil_printf("  controller reset: %s (USBCMD=0x%08X)\r\n", done ? "done" : "TIMEOUT",
		   (unsigned)cmd);
	if (!done) return;

	rc = usb_ulpi_identify();
	if (rc != 0) {
		xil_printf("  -> ULPI not usable: check 60 MHz on U18 pin1/Zynq A11 and DIR low\r\n");
		return;
	}

	/* Host configuration, exactly as U-Boot's ehci-zynq.c:
	 *   otg_ctrl      = DP_PULLDOWN | DM_PULLDOWN | EXTVBUSIND
	 *   function_ctrl = FULL_SPEED | OPMODE_NORMAL | SUSPENDM
	 *   iface_ctrl    = 0
	 *   otg_ctrl_set  = DRVVBUS | DRVVBUS_EXT   (drives CPEN -> TPS2051) */
	usb_ulpi_write(0x0A, 0x86);
	usb_ulpi_write(0x04, 0x41);
	usb_ulpi_write(0x07, 0x00);
	usb_ulpi_write(0x0B, 0x60);
	usb_ulpi_read(0x0A, &rb);
	xil_printf("  host PHY config: otg_ctrl=0x%02X (DRVVBUS set = CPEN high)\r\n", rb);

	/* controller to host mode and run */
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_MODE_OFFSET, 0x00000003U);      /* host */
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_CMD_OFFSET, 0x00080001U);       /* ITC=8 | RS */
	usleep(2000);

	/* Host must switch the port power on itself (EHCI PORTSC.PP), then poll
	 * for connect status (CCS, bit0) - the PHY only passes DP/DM through
	 * once the port is powered. */
	psc = XUsbPs_ReadReg(USB0_BASE, XUSBPS_PORTSCR1_OFFSET);
	XUsbPs_WriteReg(USB0_BASE, XUSBPS_PORTSCR1_OFFSET, psc | (1U << 12));
	usleep(20000);
	psc = XUsbPs_ReadReg(USB0_BASE, XUSBPS_PORTSCR1_OFFSET);
	xil_printf("  USBMODE=0x%08X USBCMD=0x%08X PORTSC1=0x%08X\r\n",
		   (unsigned)XUsbPs_ReadReg(USB0_BASE, XUSBPS_MODE_OFFSET),
		   (unsigned)XUsbPs_ReadReg(USB0_BASE, XUSBPS_CMD_OFFSET), (unsigned)psc);
	xil_printf("  port power=%s\r\n", (psc & (1U << 12)) ? "ON" : "off");

	if (psc & 1U) {
		xil_printf("  device CONNECTED, line state=%d (1=FS idle J)\r\n",
			   (int)((psc >> 10) & 0x3U));
	} else {
		xil_printf("  no device detected yet; polling 2 s ...\r\n");
		for (i = 0; i < 100; i++) {
			usleep(20000);
			psc = XUsbPs_ReadReg(USB0_BASE, XUSBPS_PORTSCR1_OFFSET);
			if (psc & 1U) break;
		}
		if (psc & 1U)
			xil_printf("  device CONNECTED after %d ms, line state=%d\r\n",
				   (i + 1) * 20, (int)((psc >> 10) & 0x3U));
		else
			xil_printf("  still nothing: check VBUS 5V on the port (TPS2051) and D+/D- pull-ups\r\n");
	}
}

/* ---------------- main ---------------- */
/* ================= bank34 (EMIO -> H2 header) IO console =================
 *
 * Software PWM on the 34 EMIO bits that reach the H2 header.  No PL logic is
 * involved, so this works with any bitstream that routes EMIO[33:0] out.
 * A microsecond timebase (ARM global timer) drives every channel, so each
 * channel can have an independent frequency and duty.  Resolution is 1 us and
 * jitter is a couple of us; pulses are only serviced while the loop below runs,
 * so they stop during the long blocking tests (that is expected).
 *
 * Commands (line based, echoed):
 *   s <bit> <0|1>        static level on EMIO bit 0..33
 *   w <bit> <hz> <duty>  PWM, 1..50000 Hz, duty 1..99 %
 *   f <bit> <hz>         PWM fixed 50 % duty
 *   x <bit>              stop PWM / drive low
 *   a                    all bits low, PWM off
 *   l                    list active channels
 *   q                    back to the single-key menu
 */
#define IO_N 34u

static u8  io_level[IO_N];
static u8  io_pwm_on[IO_N];
static u32 io_pwm_per_us[IO_N];
static u32 io_pwm_duty_us[IO_N];
static u32 io_pwm_t0_us[IO_N];

/* The ARM global timer counts at core clock / 2.  The BSP's COUNTS_PER_SECOND
 * expands to XPAR_CPU_CORTEXA9_0_CPU_CLK_FREQ_HZ, which this header set never
 * defines, so spell the rate out: IO PLL 1000 MHz -> CPU 666.67 MHz -> 333.3
 * counts/us (0.1 % error, irrelevant here). */
#define IO_COUNTS_PER_US 333U

static u32 io_now_us(void)
{
	XTime t;

	XTime_GetTime(&t);
	return (u32)((u64)t / (u64)IO_COUNTS_PER_US);
}

static void io_flush(void)
{
	u32 lo = 0U, hi = 0U, i;

	for (i = 0U; i < 32U; i++)
		if (io_level[i]) lo |= (1U << i);
	for (i = 32U; i < IO_N; i++)
		if (io_level[i]) hi |= (1U << (i - 32U));
	XGpioPs_Write(&GpioPs, 2, lo);
	XGpioPs_Write(&GpioPs, 3, hi);
}

static void io_service(void)
{
	u32 i, now, ph, lvl;
	int dirty = 0;

	for (i = 0U; i < IO_N; i++) {
		if (!io_pwm_on[i]) continue;
		now = io_now_us();
		ph  = (now - io_pwm_t0_us[i]) % io_pwm_per_us[i];
		lvl = (ph < io_pwm_duty_us[i]) ? 1U : 0U;
		if (lvl != io_level[i]) {
			io_level[i] = (u8)lvl;
			dirty = 1;
		}
	}
	if (dirty) io_flush();
}

static void io_help(void)
{
	xil_printf("\r\n[IO] bank34 via EMIO -> H2 header (software PWM, 1 us tick)\r\n");
	xil_printf("  s <bit> <0|1>        static level   (bit 0..33)\r\n");
	xil_printf("  w <bit> <hz> <duty>  PWM 1..50000 Hz, duty 1..99 %%\r\n");
	xil_printf("  f <bit> <hz>         PWM fixed 50 %% duty\r\n");
	xil_printf("  x <bit>              stop PWM, drive low\r\n");
	xil_printf("  a = all low,  l = list,  q = quit\r\n");
}

/* line reader that keeps the PWM service running while waiting */
static int io_getline(char *buf, int max)
{
	int n = 0, c;

	for (;;) {
		c = uart_getkey();
		if (c < 0) { io_service(); continue; }
		if (c == '\r' || c == '\n') { xil_printf("\r\n"); buf[n] = '\0'; return n; }
		if ((c == 8 || c == 127) && n > 0) { n--; xil_printf("\b \b"); continue; }
		if (n < max - 1 && c >= 32 && c < 127) { buf[n++] = (char)c; xil_printf("%c", c); }
	}
}

static void io_console(void)
{
	char line[48];
	int bit, v1, v2, i;

	io_help();
	/* all 34 EMIO bits as outputs */
	XGpioPs_SetDirection(&GpioPs, 2, 0x00000000U);
	XGpioPs_SetDirection(&GpioPs, 3, ~(3U << 0));
	io_flush();

	for (;;) {
		xil_printf("io> ");
		if (io_getline(line, (int)sizeof line) == 0) continue;

		if (line[0] == 'q' || line[0] == 'Q') return;

		if (line[0] == 'l' || line[0] == 'L') {
			xil_printf("  bit  mode   freq      duty\r\n");
			for (i = 0; i < (int)IO_N; i++) {
				if (io_pwm_on[i]) {
					xil_printf("  %3d  PWM    %6d Hz  %3d %%\r\n", i,
						   1000000 / (int)io_pwm_per_us[i],
						   (int)(io_pwm_duty_us[i] * 100U / io_pwm_per_us[i]));
				} else if (io_level[i]) {
					xil_printf("  %3d  HIGH\r\n", i);
				}
			}
			continue;
		}

		if (line[0] == 'a' || line[0] == 'A') {
			for (i = 0; i < (int)IO_N; i++) { io_pwm_on[i] = 0U; io_level[i] = 0U; }
			io_flush();
			xil_printf("  all bits low, PWM off\r\n");
			continue;
		}

		if (line[0] == 's' || line[0] == 'S') {
			if (sscanf(line + 1, "%d %d", &bit, &v1) == 2 && bit >= 0 && bit < (int)IO_N) {
				io_pwm_on[bit] = 0U;
				io_level[bit] = v1 ? 1U : 0U;
				io_flush();
				xil_printf("  EMIO%d = %d\r\n", bit, v1 ? 1 : 0);
			} else {
				xil_printf("  usage: s <bit 0-33> <0|1>\r\n");
			}
			continue;
		}

		if (line[0] == 'w' || line[0] == 'W') {
			if (sscanf(line + 1, "%d %d %d", &bit, &v1, &v2) == 3 &&
			    bit >= 0 && bit < (int)IO_N && v1 >= 1 && v1 <= 50000 && v2 >= 1 && v2 <= 99) {
				io_pwm_per_us[bit]  = 1000000U / (u32)v1;
				io_pwm_duty_us[bit] = io_pwm_per_us[bit] * (u32)v2 / 100U;
				if (io_pwm_duty_us[bit] == 0U) io_pwm_duty_us[bit] = 1U;
				io_pwm_t0_us[bit]   = io_now_us();
				io_pwm_on[bit]      = 1U;
				xil_printf("  EMIO%d PWM %d Hz, duty %d %% (period %d us)\r\n",
					   bit, v1, v2, (int)io_pwm_per_us[bit]);
			} else {
				xil_printf("  usage: w <bit> <hz 1-50000> <duty 1-99>\r\n");
			}
			continue;
		}

		if (line[0] == 'f' || line[0] == 'F') {
			if (sscanf(line + 1, "%d %d", &bit, &v1) == 2 &&
			    bit >= 0 && bit < (int)IO_N && v1 >= 1 && v1 <= 50000) {
				io_pwm_per_us[bit]  = 1000000U / (u32)v1;
				io_pwm_duty_us[bit] = io_pwm_per_us[bit] / 2U;
				if (io_pwm_duty_us[bit] == 0U) io_pwm_duty_us[bit] = 1U;
				io_pwm_t0_us[bit]   = io_now_us();
				io_pwm_on[bit]      = 1U;
				xil_printf("  EMIO%d PWM %d Hz, fixed 50 %%\r\n", bit, v1);
			} else {
				xil_printf("  usage: f <bit> <hz 1-50000>\r\n");
			}
			continue;
		}

		if (line[0] == 'x' || line[0] == 'X') {
			if (sscanf(line + 1, "%d", &bit) == 1 && bit >= 0 && bit < (int)IO_N) {
				io_pwm_on[bit] = 0U;
				io_level[bit]  = 0U;
				io_flush();
				xil_printf("  EMIO%d stopped (low)\r\n", bit);
			} else {
				xil_printf("  usage: x <bit>\r\n");
			}
			continue;
		}

		xil_printf("  ? unknown - 'q' quits, 'l' lists\r\n");
	}
}

int main(void)
{
	XEmacPs_Config *EmacCfg;
	XQspiPs_Config *QspiCfg;
	XSdPs_Config *SdCfg;
	/* NOTE: do not declare UsbCfg here - a local would shadow the file-scope
	 * pointer used by test_usb(), which then gets NULL and trips the
	 * Xil_AssertNonvoid() inside XUsbPs_CfgInitialize (infinite loop). */
	XGpioPs_Config *GpioPsCfg;
	XUartPs_Config *UartCfg;
	int Status, any_fail = 0;
	int c;

	g_boot = 0xA5U;

	/* This image is built -mfloat-abi=hard, so the compiler emits VFP
	 * instructions (e.g. the 'vpush {d8}' at the top of xil_vprintf).
	 * Nothing enables CP10/CP11 after rst -processor + ps7_init, so the
	 * first VFP instruction raises an undefined-instruction exception and
	 * the CPU vectors into the (unmapped) table at 0x0.  Enable the FPU
	 * before the first statement that can touch it. */
	{
		u32 cpacr;
		__asm__ volatile ("mrc p15, 0, %0, c1, c0, 2" : "=r" (cpacr));
		cpacr |= (0xFU << 20);          /* full access to CP10/CP11 */
		__asm__ volatile ("mcr p15, 0, %0, c1, c0, 2" : : "r" (cpacr));
		__asm__ volatile ("isb");
		__asm__ volatile ("mov r0, #0x40000000" : : : "r0"); /* FPEXC.EN */
		__asm__ volatile ("vmsr fpexc, r0");
	}

	/* ---------- stage 0: UART1 first, so every later step is traceable
	 * on the console even if a peripheral access hangs the bus ---------- */
	g_boot = 1U;
	UartCfg = XUartPs_LookupConfig(UART1_BASE);
	g_boot = 0x11U;
	Status = XUartPs_CfgInitialize(&Uart, UartCfg, UART1_BASE);
	g_boot = 0x12U;
	if (Status != XST_SUCCESS) { any_fail = 1; }
	XUartPs_SetBaudRate(&Uart, 115200);
	g_boot = 0x13U;
	XUartPs_SetOperMode(&Uart, XUARTPS_OPER_MODE_NORMAL);
	/* The BSP reset path leaves the transmitter idle in a pending-break /
	 * FIFO-full state (CR.STOPBREAK set, SR.TXFULL stuck at 1), which makes
	 * outbyte() spin forever and the console silent.  A hard channel reset
	 * in the order TX_DIS -> RXRST|TXRST -> TX_EN clears it. */
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x0000000CU);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x00000003U);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x00000014U);
	usleep(1000);
	g_boot = 0x14U;
	xil_printf("\r\n[0] uart1 up @115200, build stage %d\r\n", (int)DEMO_STAGE);
	banner();

#if (DEMO_STAGE < 1)
	xil_printf("stage 0: uart path verified, staying here\r\n");
	for (;;) {
		if (uart_getkey() >= 0)
			xil_printf("  uart rx ok\r\n");
	}
#endif

#if (DEMO_STAGE >= 1)
	g_boot = 2U;
	Status = XGpio_Initialize(&GpioLeds, LED_GPIO_BASE);
	xil_printf("[1] axi_gpio0 %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;

	g_boot = 3U;
	Status = XGpio_Initialize(&GpioHdmi, HDMI_GPIO_BASE);
	xil_printf("[2] axi_gpio1 %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;

	g_boot = 4U;
	GpioPsCfg = XGpioPs_LookupConfig(GPIOPS_BASE);
	Status = XGpioPs_CfgInitialize(&GpioPs, GpioPsCfg, GPIOPS_BASE);
	xil_printf("[3] gpiops %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;

	/* IIC is brought up lazily inside test_eeprom(): a slave that was left
	 * mid-transfer can hold SDA low, and XIic_Initialize() then spins in
	 * its bus-free wait, blocking the whole boot. */
	xil_printf("[4] axi_iic deferred to test_eeprom\r\n");

	g_boot = 5U;
	QspiCfg = XQspiPs_LookupConfig(QSPI_BASE);
	Status = XQspiPs_CfgInitialize(&Qspi, QspiCfg, QSPI_BASE);
	xil_printf("[5] qspi %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;

	g_boot = 6U;
	SdCfg = XSdPs_LookupConfig(SD0_BASE);
	Status = XSdPs_CfgInitialize(&Sd, SdCfg, SD0_BASE);
	xil_printf("[6] sd0 %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;

	UsbCfg = XUsbPs_LookupConfig(USB0_BASE);
	Status = XUsbPs_CfgInitialize(&Usb, UsbCfg, USB0_BASE);
	xil_printf("[7] usb0 %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;
#endif

#if (DEMO_STAGE >= 2)
	EmacCfg = XEmacPs_LookupConfig(GEM_BASE);
	Status = XEmacPs_CfgInitialize(&Emac, EmacCfg, GEM_BASE);
	xil_printf("[8] gem %s\r\n", (Status == XST_SUCCESS) ? "ok" : "FAIL");
	if (Status != XST_SUCCESS) any_fail = 1;
#endif

#if (DEMO_STAGE >= 3)
	/* --- repair the stale-FSBL SLCR/MIO damage (ENET0/SDIO0/USB0) --- */
	xil_printf("[9] ps_repair ...\r\n");
	ps_repair();
	xil_printf("[9] ps_repair done\r\n");
#endif

#if (DEMO_STAGE >= 2)
	/* SDT config table ships mdioproducer-baseaddr = 0, so the XEmacPs
	 * MDIO helpers would talk to address 0x0.  Point them at the real
	 * GEM and switch the MDIO master on (XEmacPs_Start does this, but
	 * this demo polls the PHY without starting the MAC). */
	if (Emac.Config.MdioProducerBaseAddr == 0U)
		Emac.Config.MdioProducerBaseAddr = (UINTPTR)GEM_BASE;
	XEmacPs_WriteReg(GEM_BASE, XEMACPS_NWCTRL_OFFSET,
			 XEMACPS_NWCTRL_MDEN_MASK);
	xil_printf("[a] mdio master on\r\n");
#endif

	if (any_fail)
		xil_printf("WARNING: some peripherals failed to init\r\n");

	/* ---------- run everything once at boot ---------- */
#if (DEMO_STAGE >= 9)
	g_boot = 0x10U;
	if (TEST_MASK & 0x001) test_led_key();
	if (TEST_MASK & 0x002) test_uart();
	if (TEST_MASK & 0x004) test_hdmi();
	if (TEST_MASK & 0x008) test_emio();
	if (TEST_MASK & 0x010) test_ddr();
	if (TEST_MASK & 0x020) test_eth();
	if (TEST_MASK & 0x040) test_qspi();
	if (TEST_MASK & 0x080) test_sd();
	if (TEST_MASK & 0x100) test_usb();
	if (TEST_MASK & 0x200) test_eeprom();

	xil_printf("\r\n--- all tests done ---\r\n");
#else
	xil_printf("stage %d: all initialisation steps verified, halting\r\n",
		   (int)DEMO_STAGE);
	for (;;) {
		if (uart_getkey() >= 0)
			xil_printf("  uart rx ok\r\n");
	}
#endif

	/* ---------- interactive menu on COM3 ---------- */
	for (;;) {
		xil_printf("\r\n> key: 1-9/a = test, r = run all, i = IO console (bank34)\r\n");
		while ((c = uart_getkey()) < 0) {
			io_service();        /* keep software PWM alive while idle */
#if ETH_PACKET_TEST
			eth_net_poll();      /* keep answering ping while idle */
#endif
		}
		switch (c) {
		case '1': test_led_key(); break;
		case '2': test_uart(); break;
		case '3': test_eeprom(); break;
		case '4': test_hdmi(); break;
		case '5': test_emio(); break;
		case '6': test_ddr(); break;
		case '7': test_eth(); break;
		case '8': test_qspi(); break;
		case '9': test_sd(); break;
		case 'a': case 'A': test_usb(); break;
		case 'i': case 'I': io_console(); break;
		case 'r': case 'R':
			test_led_key(); test_uart();
			test_hdmi(); test_emio(); test_ddr();
			test_eth(); test_qspi(); test_sd(); test_usb();
			xil_printf("\r\n--- all tests done ---\r\n");
			break;
		default:
			xil_printf("  unknown key '%c'\r\n", c);
			break;
		}
	}
	return 0;
}
