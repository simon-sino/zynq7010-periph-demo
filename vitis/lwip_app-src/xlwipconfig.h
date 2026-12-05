/* Hand-written replacement for the CMake-generated xlwipconfig.h.
 * Only the Zynq GEM adapter is enabled; the AXI-Ethernet/EMAClite paths stay
 * compiled out because XLWIP_CONFIG_INCLUDE_* is undefined for them.
 */
#ifndef __XLWIPCONFIG_H_
#define __XLWIPCONFIG_H_

#define XLWIP_CONFIG_INCLUDE_GEM        1
#define XLWIP_CONFIG_N_TX_DESC          32
#define XLWIP_CONFIG_N_RX_DESC          32
#define XLWIP_CONFIG_N_TX_COALESCE      1
#define XLWIP_CONFIG_N_RX_COALESCE      1
#define XLWIP_CONFIG_EMAC_NUMBER        0

#endif
