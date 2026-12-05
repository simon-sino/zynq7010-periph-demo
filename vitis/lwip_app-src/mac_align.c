#include "mac_align.h"

void *mac_aligned(const unsigned char *mac)
{
	static unsigned int buf[2] __attribute__((aligned(4)));
	unsigned char *p = (unsigned char *)buf;
	int i;

	for (i = 0; i < 6; i++)
		p[i] = mac[i];
	return (void *)buf;
}
