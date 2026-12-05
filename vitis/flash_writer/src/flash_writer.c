/*
 * flash_writer -- program the on-board QSPI flash (W25Q256FV) from a buffer in
 * DDR, so a BOOT.bin can be installed without Vivado's hw_cfgmem helper
 * bitstreams (this Vitis/Vivado install ships none: program_hw_cfgmem fails
 * with "qspi_xc7z010_pullnone.bit not found").
 *
 * Host side (tools/flash_bootbin.sh) does:
 *   dow  flash_writer.elf
 *   dow -data BOOT.bin 0x08000000
 *   mwr 0x07FFF004 0x08000000      (src)
 *   mwr 0x07FFF008 <size>          (len)
 *   mwr 0x07FFF010 0               (status = idle)
 *   mwr 0x07FFF000 0x464C5348      ("FLSH" - go)
 *   con                            (app erases/programs/verifies, then sets
 *                                   status 2 = done, 3 = error)
 *
 * Only PS peripherals are used (UART1 + QSPI), no PL, so the PL may hold
 * anything (or nothing) while this runs.
 */
#include "xparameters.h"
#include "xil_printf.h"
#include "xil_io.h"
#include "xuartps.h"
#include "xqspips.h"

#define UART1_BASE      0xE0001000U
#define QSPI_BASE       XPAR_XQSPIPS_0_BASEADDR

#define HDR_BASE        0x07FFF000U
#define HDR_MAGIC       (*(volatile u32 *)(HDR_BASE + 0x00))
#define HDR_SRC         (*(volatile u32 *)(HDR_BASE + 0x04))
#define HDR_LEN         (*(volatile u32 *)(HDR_BASE + 0x08))
#define HDR_STATUS      (*(volatile u32 *)(HDR_BASE + 0x10))
#define HDR_PROGRESS    (*(volatile u32 *)(HDR_BASE + 0x14))

#define MAGIC_GO        0x464C5348U      /* "FLSH" */
#define ST_IDLE 0U
#define ST_RUN  1U
#define ST_OK   2U
#define ST_ERR  3U

#define SECTOR_64K      0x00010000U
#define PAGE_SIZE       256U

/* W25Q256 opcodes */
#define CMD_WREN        0x06U
#define CMD_RDSR1       0x05U
#define CMD_READ        0x03U
#define CMD_PAGE_PROG   0x02U
#define CMD_ERASE_64K   0xD8U
#define CMD_JEDEC       0x9FU

static XQspiPs Qspi;
static u8 cmd_buf[PAGE_SIZE + 4];
static u8 rsp_buf[PAGE_SIZE + 4];

static void fpu_enable(void)
{
	u32 cpacr;

	__asm__ volatile ("mrc p15, 0, %0, c1, c0, 2" : "=r" (cpacr));
	cpacr |= (0xFU << 20);
	__asm__ volatile ("mcr p15, 0, %0, c1, c0, 2" : : "r" (cpacr));
	__asm__ volatile ("isb");
	__asm__ volatile ("mov r0, #0x40000000" : : : "r0");
	__asm__ volatile ("vmsr fpexc, r0");
}

static void console_init(void)
{
	XUartPs uart;
	XUartPs_Config *cfg = XUartPs_LookupConfig(UART1_BASE);

	(void)XUartPs_CfgInitialize(&uart, cfg, UART1_BASE);
	XUartPs_SetBaudRate(&uart, 115200);
	XUartPs_SetOperMode(&uart, XUARTPS_OPER_MODE_NORMAL);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x0000000CU);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x00000003U);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x00000014U);
}

static int qspi_cmd(const u8 *tx, u8 *rx, u32 n)
{
	return XQspiPs_PolledTransfer(&Qspi, (u8 *)tx, rx, n);
}

static int flash_wren(void)
{
	u8 t[1], r[1];

	t[0] = CMD_WREN;
	return qspi_cmd(t, r, 1);
}

static void flash_wait_idle(void)
{
	u8 t[2], r[2];
	u32 spin = 0;

	t[0] = CMD_RDSR1;
	t[1] = 0;
	for (;;) {
		(void)qspi_cmd(t, r, 2);
		if ((r[1] & 0x01U) == 0)
			break;
		if (++spin > 20000000U) {
			xil_printf("  flash busy timeout\r\n");
			break;
		}
	}
}

static int flash_erase_64k(u32 addr)
{
	u8 t[4], r[4];

	flash_wren();
	t[0] = CMD_ERASE_64K;
	t[1] = (u8)(addr >> 16);
	t[2] = (u8)(addr >> 8);
	t[3] = (u8)addr;
	if (qspi_cmd(t, r, 4) != XST_SUCCESS)
		return -1;
	flash_wait_idle();
	return 0;
}

static int flash_program_page(u32 addr, const u8 *src, u32 n)
{
	u32 i;
	u8 *t = cmd_buf;

	flash_wren();
	t[0] = CMD_PAGE_PROG;
	t[1] = (u8)(addr >> 16);
	t[2] = (u8)(addr >> 8);
	t[3] = (u8)addr;
	for (i = 0; i < n; i++)
		t[4 + i] = src[i];
	if (qspi_cmd(t, rsp_buf, n + 4) != XST_SUCCESS)
		return -1;
	flash_wait_idle();
	return 0;
}

static int flash_read(u32 addr, u8 *dst, u32 n)
{
	u32 i;
	u8 *t = cmd_buf;

	t[0] = CMD_READ;
	t[1] = (u8)(addr >> 16);
	t[2] = (u8)(addr >> 8);
	t[3] = (u8)addr;
	for (i = 0; i < n; i++)
		t[4 + i] = 0;
	if (qspi_cmd(t, rsp_buf, n + 4) != XST_SUCCESS)
		return -1;
	for (i = 0; i < n; i++)
		dst[i] = rsp_buf[4 + i];
	return 0;
}

int main(void)
{
	XQspiPs_Config *cfg;
	u8 id[4], rb[PAGE_SIZE];
	u32 addr, off, chunk, bad, i;
	u32 src;
	u32 len;

	fpu_enable();
	console_init();
	xil_printf("\r\n=== QSPI flash writer (W25Q256FV) ===\r\n");

	cfg = XQspiPs_LookupConfig(QSPI_BASE);
	if (XQspiPs_CfgInitialize(&Qspi, cfg, QSPI_BASE) != XST_SUCCESS) {
		xil_printf("  QSPI init FAILED\r\n");
		HDR_STATUS = ST_ERR;
		for (;;)
			;
	}
	XQspiPs_SetOptions(&Qspi, XQSPIPS_MANUAL_START_OPTION |
			   XQSPIPS_FORCE_SSELECT_OPTION);
	XQspiPs_SetClkPrescaler(&Qspi, XQSPIPS_CLK_PRESCALE_8);

	{
		u8 t[4] = { CMD_JEDEC, 0, 0, 0 };
		if (qspi_cmd(t, id, 4) == XST_SUCCESS)
			xil_printf("  JEDEC: %02X %02X %02X\r\n", id[1], id[2], id[3]);
	}

	xil_printf("  waiting for host command at 0x%08X ...\r\n", HDR_BASE);
	while (HDR_MAGIC != MAGIC_GO)
		;

	src = HDR_SRC;
	len = HDR_LEN;
	HDR_STATUS = ST_RUN;
	HDR_PROGRESS = 0;
	xil_printf("  src=0x%08X len=%u (%u KB)\r\n", (unsigned)src,
		   (unsigned)len, (unsigned)(len / 1024U));

	if (len == 0U || len > (16U * 1024U * 1024U)) {
		xil_printf("  bad length\r\n");
		HDR_STATUS = ST_ERR;
		for (;;)
			;
	}

	/* erase: 64 KB blocks covering the image */
	for (addr = 0; addr < len; addr += SECTOR_64K) {
		xil_printf("  erase 0x%06X\r\n", (unsigned)addr);
		if (flash_erase_64k(addr) != 0) {
			xil_printf("  erase FAILED\r\n");
			HDR_STATUS = ST_ERR;
			for (;;)
				;
		}
	}

	/* program in 256 byte pages */
	off = 0;
	while (off < len) {
		chunk = len - off;
		if (chunk > PAGE_SIZE)
			chunk = PAGE_SIZE;
		if (flash_program_page(off, (const u8 *)(src + off), chunk) != 0) {
			xil_printf("  program FAILED at 0x%06X\r\n", (unsigned)off);
			HDR_STATUS = ST_ERR;
			for (;;)
				;
		}
		off += chunk;
		HDR_PROGRESS = off;
		if (off == PAGE_SIZE) {
			u8 d1[16], d2[16];
			u32 k;

			(void)flash_read(0, d1, 16);
			for (k = 0; k < 16; k++)
				d2[k] = ((const u8 *)(src))[k];
			xil_printf("  [dbg] read: ");
			for (k = 0; k < 16; k++)
				xil_printf("%02X ", d1[k]);
			xil_printf("\r\n  [dbg] want: ");
			for (k = 0; k < 16; k++)
				xil_printf("%02X ", d2[k]);
			xil_printf("\r\n");
		}
	}
	xil_printf("  programmed %u bytes, verifying ...\r\n", (unsigned)len);

	/* verify */
	bad = 0;
	for (off = 0; off < len; off += PAGE_SIZE) {
		chunk = len - off;
		if (chunk > PAGE_SIZE)
			chunk = PAGE_SIZE;
		if (flash_read(off, rb, chunk) != 0) {
			bad++;
			break;
		}
		for (i = 0; i < chunk; i++) {
			if (rb[i] != ((const u8 *)(src + off))[i]) {
				xil_printf("  mismatch at 0x%06X: %02X != %02X\r\n",
					   (unsigned)(off + i), rb[i],
					   ((const u8 *)(src + off))[i]);
				bad++;
				break;
			}
		}
		if (bad > 4)
			break;
	}

	if (bad == 0) {
		xil_printf("  VERIFY OK -- QSPI image written (%u bytes)\r\n", (unsigned)len);
		HDR_STATUS = ST_OK;
	} else {
		xil_printf("  VERIFY FAILED (%u mismatching pages)\r\n", (unsigned)bad);
		HDR_STATUS = ST_ERR;
	}
	for (;;)
		;
	return 0;
}
