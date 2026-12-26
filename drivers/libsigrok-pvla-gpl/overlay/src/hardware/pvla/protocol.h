/*
 * This file is part of the libsigrok project.
 *
 * Copyright (C) 2026 Gregory Jackson
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

#ifndef LIBSIGROK_HARDWARE_PVLA_PROTOCOL_H
#define LIBSIGROK_HARDWARE_PVLA_PROTOCOL_H

#include <stdint.h>
#include <glib.h>
#include <libusb.h>
#include <libsigrok/libsigrok.h>
#include "libsigrok-internal.h"
#include "pvla_wire.h"

#define LOG_PREFIX "pvla"

#define PVLA_VID			0x0403
#define PVLA_PID			0x601f	/* FT601. Not FT2232 0403:6010. */
#define PVLA_PIPE_OUT			0x02
#define PVLA_PIPE_IN			0x82
#define PVLA_EP_SESSION			0x01
#define PVLA_FIFO_CH0			0
#define PVLA_USB_IFACE_COMM		0
#define PVLA_USB_IFACE_DATA		1
#define PVLA_NUM_CHANNELS		16
#define PVLA_CHUNK_BYTES		4096	/* FPGA 1024-word / 4 KiB TX burst */
#define PVLA_NFLIGHT			4
#define PVLA_DEFAULT_SAMPLERATE		SR_MHZ(200)
#define PVLA_OV_BYTES			256

#define PVLA_VENDOR			"PVLA"
#define PVLA_MODEL			"Alchitry Au V2 Ft+"

struct pvla_d3xx;

struct dev_context {
	uint64_t cur_samplerate;
	uint64_t limit_samples;
	uint64_t samples_sent;
	uint64_t capture_ratio;
	int acquisition_running;
	int stop_pending;
	int stop_scheduled;
	int use_d3xx;
	int delivered;
	uint32_t dump_need;
	uint32_t dump_wire;	/* dump_need rounded up to a 4 KiB FT601 block (includes pad) */
	uint32_t dump_got;
	uint32_t pretrig;
	int width_mode;
	int rate_div;
	uint8_t *dump_buf;
	/* Tail of a 4 KiB D3XX IN read not yet consumed by the caller. */
	uint8_t rx_buf[PVLA_CHUNK_BYTES];
	uint32_t rx_len;
	uint32_t rx_off;
	int64_t last_rx_us;

	/* libusb acquire (IF0 session + IF1 bulk IN). */
	struct libusb_transfer *transfers[PVLA_NFLIGHT];
	uint8_t *usb_buf[PVLA_NFLIGHT];
	int need_session[PVLA_NFLIGHT];
	int inflight[PVLA_NFLIGHT];
	unsigned int submitted;
	uint32_t sess;

	/* D3XX overlapped IN. */
	struct pvla_d3xx *d3xx;
};

SR_PRIV int pvla_dev_open(struct sr_dev_inst *sdi);
SR_PRIV int pvla_dev_close(struct sr_dev_inst *sdi);
SR_PRIV int pvla_acquisition_start(const struct sr_dev_inst *sdi);
SR_PRIV int pvla_acquisition_stop(struct sr_dev_inst *sdi);
SR_PRIV void pvla_abort_acquisition(const struct sr_dev_inst *sdi);

#endif
