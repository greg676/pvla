/*
 * PVLA 8-channel packing: four 8-bit samples per little-endian USB word.
 * PulseView unitsize=1 so the USB bytes are the sample bytes.
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint32_t pack_word(uint8_t s0, uint8_t s1, uint8_t s2, uint8_t s3)
{
	return (uint32_t)s0 | ((uint32_t)s1 << 8) | ((uint32_t)s2 << 16) |
	       ((uint32_t)s3 << 24);
}

int main(void)
{
	uint32_t w0 = pack_word(0, 1, 2, 3);
	uint32_t w1 = pack_word(4, 5, 6, 7);
	unsigned char buf[8];
	int i;

	if (w0 != 0x03020100u) {
		fprintf(stderr, "word0 0x%08x\n", w0);
		return 1;
	}
	if (w1 != 0x07060504u) {
		fprintf(stderr, "word1 0x%08x\n", w1);
		return 1;
	}
	memcpy(buf, &w0, 4);
	memcpy(buf + 4, &w1, 4);
	for (i = 0; i < 8; i++) {
		if (buf[i] != (unsigned char)i) {
			fprintf(stderr, "sample %d = %u\n", i, buf[i]);
			return 1;
		}
	}
	if (strcmp("pvla", "pvla") != 0)
		return 1;
	puts("PASS unpack 8ch 4-samples/word (D0..D7)");
	return 0;
}
