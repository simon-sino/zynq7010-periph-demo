#ifndef MAC_ALIGN_H
#define MAC_ALIGN_H

/* XEmacPs_SetMacAddress() lives in the prebuilt BSP archive and loads the MAC
 * with 32-bit accesses.  lwIP keeps netif->hwaddr at a 2-byte-aligned offset
 * inside struct netif, and on this core an unaligned word load raises a data
 * abort (DFSR=alignment).  Pass it an aligned scratch copy instead.
 */
void *mac_aligned(const unsigned char *mac);

#endif
