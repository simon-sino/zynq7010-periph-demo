/* Byte-wise memcpy/memset/memmove for this core.
 *
 * newlib's implementations (prebuilt, compiled with unaligned accesses
 * enabled) copy 4 bytes at a time and raise a data abort when the
 * destination is not word aligned - which happens naturally inside lwIP
 * (e.g. struct netif's hwaddr sits at a 2-byte-aligned offset).  Overriding
 * them here makes every caller safe regardless of alignment.
 */
#include <stddef.h>

void *memcpy(void *dst, const void *src, size_t n)
{
	volatile unsigned char *d = (volatile unsigned char *)dst;
	const unsigned char *s = (const unsigned char *)src;

	while (n--)
		*d++ = *s++;
	return dst;
}

void *memmove(void *dst, const void *src, size_t n)
{
	volatile unsigned char *d = (volatile unsigned char *)dst;
	const unsigned char *s = (const unsigned char *)src;

	if (d == s || n == 0)
		return dst;
	if (d < s) {
		while (n--)
			*d++ = *s++;
	} else {
		d += n;
		s += n;
		while (n--)
			*--d = *--s;
	}
	return dst;
}

void *memset(void *dst, int c, size_t n)
{
	volatile unsigned char *d = (volatile unsigned char *)dst;

	while (n--)
		*d++ = (unsigned char)c;
	return dst;
}

int memcmp(const void *a, const void *b, size_t n)
{
	const unsigned char *p = (const unsigned char *)a;
	const unsigned char *q = (const unsigned char *)b;

	while (n--) {
		if (*p != *q)
			return (int)*p - (int)*q;
		p++;
		q++;
	}
	return 0;
}
