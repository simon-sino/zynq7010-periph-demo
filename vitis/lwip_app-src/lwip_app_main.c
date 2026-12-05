/*
 * lwip_app -- stock Xilinx lwIP 2.2.0 (lwip220) on GEM0, built outside the
 * Vitis library mechanism because this Vitis 2026.1 install does not expose
 * lwip220 to ps7_cortexa9_0 (domain.get_applicable_libs() lists only
 * xilffs/xilflash/xilrsa/xilskey/xiltimer).
 *
 * Stack: Vitis/data/embeddedsw/ThirdParty/sw_services/lwip220_v1_4/src
 *        (lwIP 2.2.0 + Xilinx contrib port: xemacpsif driver, raw API)
 *
 * App: RAW API, NO_SYS=1, polled (no GIC/timer plumbing): a TCP echo server
 *      on port 7.  ARP and ICMP (ping) are handled by the stack itself.
 */
#include "xparameters.h"
#include "xil_printf.h"
#include "xil_io.h"
#include "xil_cache.h"
#include "xuartps.h"
#include "xil_exception.h"
#include "xemacps.h"
#include "netif/xemacpsif.h"

#include "lwip/init.h"
#include "lwip/netif.h"
#include "lwip/ip_addr.h"
#include "lwip/tcp.h"
#include "lwip/timeouts.h"
#include "lwip/err.h"
#include "netif/xadapter.h"

#define UART1_BASE          0xE0001000U
#define GLOBAL_TIMER_LO     0xF8F00200U   /* Cortex-A9 global timer, 100 MHz */

#define BOARD_IP0 169
#define BOARD_IP1 254
#define BOARD_IP2 161
#define BOARD_IP3 100

static struct netif server_netif;
static unsigned char mac_ethernet_address[] = { 0x00, 0x0a, 0x35, 0x01, 0x02, 0x03 };

static XUartPs Uart;

/* ---------------------------------------------------------------- sys_now
 * lwIP needs a millisecond tick.  The port's sys_arch.c implements sys_now()
 * with xTaskGetTickCount() (FreeRTOS only), so a NO_SYS build must supply its
 * own.  The global timer always runs and needs no setup.
 */
u32_t sys_now(void)
{
	static u32_t last;
	static u64_t ticks;

	u32_t now = Xil_In32(GLOBAL_TIMER_LO);

	ticks += (u32_t)(now - last);      /* handles 32-bit wrap */
	last = now;
	return (u32_t)(ticks >> 17);       /* 100 MHz / 2^17 = 763 Hz ~= ms */
}



/* ---- per-mode stacks ---------------------------------------------------
 * boot.S normally sets these up; this hand-rolled link does not include it,
 * so every exception mode runs with sp=0 and a handler faults again before it
 * can report anything.  Give ABT/UND/IRQ their own stacks.
 */
static u32 abt_stack[512] __attribute__((aligned(8)));
static u32 und_stack[512] __attribute__((aligned(8)));
static u32 irq_stack[512] __attribute__((aligned(8)));

static void setup_exception_stacks(void)
{
	__asm__ volatile (
		"msr cpsr_c, #0xD7\n"      /* ABT, IRQ+FIQ masked */
		"mov sp, %0\n"
		"msr cpsr_c, #0xDB\n"      /* UND */
		"mov sp, %1\n"
		"msr cpsr_c, #0xD2\n"      /* IRQ */
		"mov sp, %2\n"
		"msr cpsr_c, #0xD3\n"      /* back to SVC */
		:: "r" (&abt_stack[512]), "r" (&und_stack[512]), "r" (&irq_stack[512])
		: "memory");
}

/* ---- abort diagnostics ------------------------------------------------- */
static void report_abort(const char *what)
{
	u32 dfar = 0, dfsr = 0, ifar = 0, ifsr = 0;
	u32 lr;
	__asm__ volatile ("mov %0, lr" : "=r" (lr));
	__asm__ volatile ("mrc p15, 0, %0, c6, c0, 0" : "=r" (dfar));
	__asm__ volatile ("mrc p15, 0, %0, c5, c0, 0" : "=r" (dfsr));
	__asm__ volatile ("mrc p15, 0, %0, c6, c0, 2" : "=r" (ifar));
	__asm__ volatile ("mrc p15, 0, %0, c5, c0, 1" : "=r" (ifsr));
	xil_printf("\r\n!! %s: DFAR=0x%08X DFSR=0x%08X IFAR=0x%08X IFSR=0x%08X LR=0x%08X\r\n",
		   what, (unsigned)dfar, (unsigned)dfsr, (unsigned)ifar,
		   (unsigned)ifsr, (unsigned)lr);
	for (;;)
		;
}

static void data_abort_handler(void *arg)    { (void)arg; report_abort("DATA ABORT"); }
static void prefetch_abort_handler(void *arg){ (void)arg; report_abort("PREFETCH ABORT"); }

/* ------------------------------------------------------------------- UART */
static void console_init(void)
{
	XUartPs_Config *cfg = XUartPs_LookupConfig(UART1_BASE);

	(void)XUartPs_CfgInitialize(&Uart, cfg, UART1_BASE);
	XUartPs_SetBaudRate(&Uart, 115200);
	XUartPs_SetOperMode(&Uart, XUARTPS_OPER_MODE_NORMAL);
	/* The BSP reset path can leave CR.STOPBREAK pending and SR.TXFULL stuck,
	 * which makes outbyte() spin forever and the console stay silent. */
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x0000000CU);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x00000003U);
	XUartPs_WriteReg(UART1_BASE, XUARTPS_CR_OFFSET, 0x00000014U);
}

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

/* ------------------------------------------------------------ TCP echo --- */
static err_t echo_recv(void *arg, struct tcp_pcb *tpcb, struct pbuf *p, err_t err)
{
	(void)arg;

	if (p == NULL) {                     /* remote closed */
		tcp_close(tpcb);
		return ERR_OK;
	}
	if (err != ERR_OK) {
		pbuf_free(p);
		return err;
	}
	tcp_recved(tpcb, p->tot_len);
	(void)tcp_write(tpcb, p->payload, p->tot_len, TCP_WRITE_FLAG_COPY);
	pbuf_free(p);
	return ERR_OK;
}

static err_t echo_accept(void *arg, struct tcp_pcb *newpcb, err_t err)
{
	(void)arg;
	(void)err;
	tcp_recv(newpcb, echo_recv);
	xil_printf("  tcp: connection from %s\r\n",
		   ip4addr_ntoa(netif_ip4_addr(netif_default)));
	return ERR_OK;
}

static void echo_init(void)
{
	struct tcp_pcb *pcb = tcp_new();

	if (pcb == NULL) {
		xil_printf("  tcp_new failed\r\n");
		return;
	}
	if (tcp_bind(pcb, IP_ADDR_ANY, 7) != ERR_OK) {
		xil_printf("  tcp_bind failed\r\n");
		return;
	}
	pcb = tcp_listen(pcb);
	tcp_accept(pcb, echo_accept);
}

/* ------------------------------------------------------------------ main */
extern char _vector_table[];      /* provided by the BSP's asm_vectors.S */

int main(void)
{
	ip_addr_t ipaddr, netmask, gw;

	/* The BSP sets VBAR in boot.S, which this hand-rolled link does not pull
	 * in, so exceptions would vector to 0x0 (empty OCM) and bounce around as
	 * zero instructions.  Point VBAR at the real table first. */
	__asm__ volatile ("mcr p15, 0, %0, c12, c0, 0"
			  :: "r" ((unsigned)_vector_table) : "memory");
	__asm__ volatile ("isb");

	fpu_enable();
	setup_exception_stacks();
	console_init();
	xil_printf("\r\n=== lwIP 2.2.0 (stock Xilinx port) on GEM0 ===\r\n");

	Xil_ExceptionInit();
	Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_DATA_ABORT_INT,
				     (Xil_ExceptionHandler)data_abort_handler, NULL);
	Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_PREFETCH_ABORT_INT,
				     (Xil_ExceptionHandler)prefetch_abort_handler, NULL);
	/* Polling design: do NOT enable IRQs here.  The port only installs its
	 * IRQ handler inside netif_add(), so enabling interrupts earlier means a
	 * pending IRQ runs Xil_ExceptionNullHandler and the app hangs for good.
	 *
	 * Caches stay off as well.  The port keeps its BD ring in emac_bd_space
	 * and makes it non-cacheable by calling Xil_SetTlbAttributes() on the
	 * BSP's translation table - which is not the active table once the FSBL
	 * has booted the image, so with caches on the GEM reads stale
	 * descriptors ("RX used bit read", RSC stuck at 0).  Uncached, every BD
	 * access lands in DDR and the polling path is deterministic. */

	lwip_init();

	IP4_ADDR(&ipaddr,  BOARD_IP0, BOARD_IP1, BOARD_IP2, BOARD_IP3);
	IP4_ADDR(&netmask, 255, 255, 0, 0);
	IP4_ADDR(&gw,      169, 254, 0, 1);

	/* The port runs PHY detection (MDIO reads) before XEmacPs_Start(), and
	 * this driver only sets NWCTRL.MDEN inside Start() - without it every
	 * MDIO read returns garbage (observed: "identity=0x10CE7C"). */
	{
		u32 nw = Xil_In32(XPAR_XEMACPS_0_BASEADDR + 0x00);
		Xil_Out32(XPAR_XEMACPS_0_BASEADDR + 0x00, nw | 0x00000010);
	}
	{
		XEmacPs_Config *c = XEmacPs_LookupConfig(XPAR_XEMACPS_0_BASEADDR);
		XEmacPs_Config *c2 = xemacps_lookup_config(XPAR_XEMACPS_0_BASEADDR);

		xil_printf("  lookupcfg driver=%p base=0x%08X | port=%p base=0x%08X\r\n",
			   (void *)c, c ? (unsigned)c->BaseAddress : 0u,
			   (void *)c2, c2 ? (unsigned)c2->BaseAddress : 0u);
	}
	xil_printf("  adding netif on 0x%08X ...\r\n", XPAR_XEMACPS_0_BASEADDR);
	if (xemac_add(&server_netif, &ipaddr, &netmask, &gw,
		      mac_ethernet_address, XPAR_XEMACPS_0_BASEADDR) == NULL) {
		xil_printf("  xemac_add FAILED\r\n");
		for (;;)
			;
	}
	netif_set_default(&server_netif);
	netif_set_up(&server_netif);

	echo_init();

	xil_printf("  netif up: MAC %02x:%02x:%02x:%02x:%02x:%02x  IP %s  port 7\r\n",
		   mac_ethernet_address[0], mac_ethernet_address[1],
		   mac_ethernet_address[2], mac_ethernet_address[3],
		   mac_ethernet_address[4], mac_ethernet_address[5],
		   ip4addr_ntoa(netif_ip4_addr(&server_netif)));
	xil_printf("  polling (no interrupts): xemacif_input + sys_check_timeouts\r\n");

	for (;;) {
		xemacif_input(&server_netif);
		sys_check_timeouts();
	}
	return 0;
}
