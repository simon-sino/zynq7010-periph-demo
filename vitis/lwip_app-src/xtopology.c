/*
 * xtopology.c -- MAC table for the Xilinx lwIP port.
 * The Vitis app template normally supplies this; when the stack is built by
 * hand it is ours to provide.  Board has a single GEM (GEM0) at
 * XPAR_XEMACPS_0_BASEADDR.
 */
#include "xparameters.h"
#include "netif/xtopology.h"

struct xtopology_t xtopology[] = {
	{ XPAR_XEMACPS_0_BASEADDR, xemac_type_emacps },
	{ 0, xemac_type_unknown }
};

/* only referenced by non-SDT builds */
int xtopology_n_emacs = 1;
