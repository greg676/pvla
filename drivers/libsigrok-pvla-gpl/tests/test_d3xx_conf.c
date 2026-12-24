/*
 * Jetson linux-arm-v8 Types.h: unsigned int BOOL.
 * sizeof(FT_TRANSFER_CONF)==56, dwURBBufferSize at 12. Keep in sync with
 * overlay protocol.c (same as proven host #include ftd3xx.h).
 */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

typedef unsigned int pvla_ft_bool;

struct pvla_pipe_xfer_conf {
	pvla_ft_bool fPipeNotUsed;
	pvla_ft_bool fNonThreadSafeTransfer;
	uint8_t bURBCount;
	uint16_t wURBBufferCount;
	uint32_t dwURBBufferSize;
	uint32_t dwStreamingSize;
};

struct pvla_xfer_conf {
	uint16_t wStructSize;
	struct pvla_pipe_xfer_conf pipe[2];
	pvla_ft_bool fStopReadingOnURBUnderrun;
	pvla_ft_bool fBitBangMode;
	pvla_ft_bool fKeepDeviceSideBufferAfterReopen;
};

int main(void)
{
	if (sizeof(struct pvla_xfer_conf) != 56) {
		fprintf(stderr, "FAIL: FT_TRANSFER_CONF %zu, want 56\n",
			sizeof(struct pvla_xfer_conf));
		return 1;
	}
	if (offsetof(struct pvla_pipe_xfer_conf, dwURBBufferSize) != 12) {
		fprintf(stderr, "FAIL: dwURBBufferSize @%zu, want 12\n",
			offsetof(struct pvla_pipe_xfer_conf, dwURBBufferSize));
		return 1;
	}
	if (sizeof(pvla_ft_bool) != 4) {
		fprintf(stderr, "FAIL: BOOL %zu, want 4\n", sizeof(pvla_ft_bool));
		return 1;
	}
	printf("PASS D3XX FT_TRANSFER_CONF 56 bytes (Types.h unsigned int BOOL)\n");
	return 0;
}
