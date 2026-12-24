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

#include <config.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include "protocol.h"

/*
 * D3XX is loaded at open(), not compile time. Jetson often has
 * libftd3xx.so without ftd3xx.h. DWORD is 32-bit in the ARM64 SDK.
 */
typedef uint32_t pvla_dword;
typedef pvla_dword pvla_status;

struct pvla_d3xx_api {
	void *lib;
	/* Linux-only; URB/stream size. Must run before FT_Create. */
	pvla_status (*SetTransferParams)(void *conf, pvla_dword fifo_id);
	pvla_status (*Create)(void *id, pvla_dword flags, void **handle);
	pvla_status (*Close)(void *handle);
	pvla_status (*SetPipeTimeout)(void *h, unsigned char pipe, pvla_dword ms);
	pvla_status (*SetStreamPipe)(void *h, unsigned char all_w,
			unsigned char all_r, unsigned char pipe, pvla_dword size);
	pvla_status (*ClearStreamPipe)(void *h, unsigned char all_w,
			unsigned char all_r, unsigned char pipe);
	pvla_status (*AbortPipe)(void *h, unsigned char pipe);
	pvla_status (*ReadPipeEx)(void *h, unsigned char pipe, unsigned char *buf,
			pvla_dword len, pvla_dword *got, pvla_dword timeout);
	pvla_status (*ReadPipeAsync)(void *h, unsigned char pipe, unsigned char *buf,
			pvla_dword len, pvla_dword *got, void *ov);
	pvla_status (*GetOverlappedResult)(void *h, void *ov, pvla_dword *got,
			int wait);
	pvla_status (*InitializeOverlapped)(void *h, void *ov);
	pvla_status (*ReleaseOverlapped)(void *h, void *ov);
};

struct pvla_d3xx {
	struct pvla_d3xx_api api;
	void *handle;
	unsigned chunk_bytes;
	unsigned char ov[PVLA_NFLIGHT][PVLA_OV_BYTES];
	unsigned char *urb[PVLA_NFLIGHT];
	int ov_inited[PVLA_NFLIGHT];
	int active[PVLA_NFLIGHT];
	int stream_on;
	int urb_error;
};

#define PVLA_FT_OK		0
/* linux-arm-v8 enum: PENDING 24, INCOMPLETE 25. Windows D2XX PENDING is 32. */
#define PVLA_FT_IO_PENDING	24
#define PVLA_FT_IO_INCOMPLETE	25
#define PVLA_FT_IO_PENDING_WIN	32
#define PVLA_D3XX_POLL_FD	(-1)
#define PVLA_D3XX_STOP_FD	(-2)

static int d3xx_status_wait(pvla_status st)
{
	return st == PVLA_FT_IO_PENDING || st == PVLA_FT_IO_INCOMPLETE
	    || st == PVLA_FT_IO_PENDING_WIN;
}

/* FT_OPEN_BY_SERIAL_NUMBER is 1; INDEX is 0x10. */
#define PVLA_FT_OPEN_BY_INDEX	0x00000010

/*
 * Jetson linux-arm-v8 Types.h: typedef unsigned int BOOL (4 bytes).
 * sizeof(FT_TRANSFER_CONF)==56, dwURBBufferSize at pipe+12. Same as the
 * proven host that #includes ftd3xx.h. GitHub copies with typedef bool
 * BOOL are 40 bytes and FT_SetTransferParams returns FT_INVALID_PARAMETER.
 */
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

static struct pvla_d3xx_api d3xx_shared;
static int d3xx_tried;

static int d3xx_dlopen(struct pvla_d3xx_api *api, const char *path)
{
	if (!path || !path[0])
		return SR_ERR;
	dlerror();
	api->lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
	return api->lib ? SR_OK : SR_ERR;
}

static int d3xx_bind(struct pvla_d3xx_api *api)
{
	const char *env, *home;
	char jetson[512];
	char *err;
	const char *path = NULL;

	env = getenv("FTD3XX_LIB");
	home = getenv("HOME");
	if (home && home[0])
		snprintf(jetson, sizeof(jetson),
			 "%s/ft601-host/d3xx/unpack/linux-arm-v8/libftd3xx.so",
			 home);
	else
		jetson[0] = '\0';

	if (d3xx_dlopen(api, env) == SR_OK)
		path = env;
	else if (d3xx_dlopen(api, jetson) == SR_OK)
		path = jetson;
	else if (d3xx_dlopen(api, "/opt/ftdi/d3xx/libftd3xx.so") == SR_OK)
		path = "/opt/ftdi/d3xx/libftd3xx.so";
	else if (d3xx_dlopen(api, "libftd3xx.so") == SR_OK)
		path = "libftd3xx.so";
	else {
		sr_info("D3XX not loaded (%s); Scan still works, acquire uses libusb.",
			dlerror());
		return SR_ERR;
	}

#define PVLA_DLSYM(field, symbol) do { \
	dlerror(); \
	api->field = dlsym(api->lib, symbol); \
	err = dlerror(); \
	if (err || !api->field) { \
		sr_err("D3XX missing %s (%s).", symbol, err ? err : "NULL"); \
		dlclose(api->lib); \
		api->lib = NULL; \
		return SR_ERR; \
	} \
} while (0)

	PVLA_DLSYM(SetTransferParams, "FT_SetTransferParams");
	PVLA_DLSYM(Create, "FT_Create");
	PVLA_DLSYM(Close, "FT_Close");
	PVLA_DLSYM(SetPipeTimeout, "FT_SetPipeTimeout");
	PVLA_DLSYM(SetStreamPipe, "FT_SetStreamPipe");
	PVLA_DLSYM(ClearStreamPipe, "FT_ClearStreamPipe");
	PVLA_DLSYM(AbortPipe, "FT_AbortPipe");
	PVLA_DLSYM(ReadPipeEx, "FT_ReadPipeEx");
	PVLA_DLSYM(ReadPipeAsync, "FT_ReadPipeAsync");
	PVLA_DLSYM(GetOverlappedResult, "FT_GetOverlappedResult");
	PVLA_DLSYM(InitializeOverlapped, "FT_InitializeOverlapped");
	PVLA_DLSYM(ReleaseOverlapped, "FT_ReleaseOverlapped");
#undef PVLA_DLSYM

	sr_info("D3XX loaded from %s.", path);
	return SR_OK;
}

static int d3xx_ensure(void)
{
	if (d3xx_tried)
		return d3xx_shared.lib ? SR_OK : SR_ERR;
	d3xx_tried = 1;
	memset(&d3xx_shared, 0, sizeof(d3xx_shared));
	return d3xx_bind(&d3xx_shared);
}

static void send_logic(const struct sr_dev_inst *sdi, void *data, size_t length)
{
	struct sr_datafeed_packet packet;
	struct sr_datafeed_logic logic;
	struct dev_context *devc;
	size_t n;

	devc = sdi->priv;
	if (!length)
		return;

	n = length;
	if (devc->limit_samples &&
	    devc->samples_sent + n / 1 > devc->limit_samples)
		n = (size_t)(devc->limit_samples - devc->samples_sent);

	if (!n)
		return;

	packet.type = SR_DF_LOGIC;
	packet.payload = &logic;
	logic.length = n;
	logic.unitsize = 1;
	logic.data = data;
	sr_session_send(sdi, &packet);
	devc->samples_sent += n;
}

static int session_list(struct sr_dev_inst *sdi, unsigned char pipe,
			uint32_t length)
{
	struct sr_usb_dev_inst *usb;
	struct dev_context *devc;
	unsigned char pkt[20];
	int got = 0;
	int rc;

	usb = sdi->conn;
	devc = sdi->priv;
	memset(pkt, 0, sizeof(pkt));
	devc->sess++;
	pkt[0] = (unsigned char)(devc->sess);
	pkt[1] = (unsigned char)(devc->sess >> 8);
	pkt[2] = (unsigned char)(devc->sess >> 16);
	pkt[3] = (unsigned char)(devc->sess >> 24);
	pkt[4] = pipe;
	pkt[8] = (unsigned char)(length);
	pkt[9] = (unsigned char)(length >> 8);
	pkt[10] = (unsigned char)(length >> 16);
	pkt[11] = (unsigned char)(length >> 24);
	rc = libusb_bulk_transfer(usb->devhdl, PVLA_EP_SESSION, pkt, 20, &got, 1000);
	if (rc != 0 || got != 20) {
		sr_err("FT601 session list failed: %s.", libusb_error_name(rc));
		return SR_ERR;
	}
	return SR_OK;
}

static int d3xx_any_active(const struct pvla_d3xx *d)
{
	unsigned int i;

	if (!d)
		return 0;
	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (d->active[i])
			return 1;
	}
	return 0;
}

static void d3xx_drain(struct pvla_d3xx *d)
{
	unsigned int i, spins;
	pvla_dword got;
	pvla_status st;

	if (!d || !d->handle)
		return;
	for (spins = 0; spins < 500 && d3xx_any_active(d); spins++) {
		for (i = 0; i < PVLA_NFLIGHT; i++) {
			if (!d->active[i])
				continue;
			got = 0;
			st = d->api.GetOverlappedResult(d->handle, d->ov[i],
							&got, 0);
			if (d3xx_status_wait(st))
				continue;
			d->active[i] = 0;
		}
		if (d3xx_any_active(d))
			g_usleep(1000);
	}
}

static void d3xx_release(struct pvla_d3xx *d)
{
	unsigned int i;

	if (!d)
		return;
	d3xx_drain(d);
	/* Hung 256 KiB URBs never complete after a 4 KiB FPGA dump. After poll. */
	if (d3xx_any_active(d) && d->handle && d->api.AbortPipe) {
		sr_info("D3XX URBs still inflight after drain; AbortPipe then Close.");
		d->api.AbortPipe(d->handle, PVLA_PIPE_IN);
		d3xx_drain(d);
	}
	if (d->stream_on && d->handle && d->api.ClearStreamPipe) {
		d->api.ClearStreamPipe(d->handle, 0, 1, 0);
		d->api.ClearStreamPipe(d->handle, 0, 0, PVLA_PIPE_IN);
		d->stream_on = 0;
	}
	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (d->ov_inited[i] && d->handle && d->api.ReleaseOverlapped)
			d->api.ReleaseOverlapped(d->handle, d->ov[i]);
		d->ov_inited[i] = 0;
		g_free(d->urb[i]);
		d->urb[i] = NULL;
	}
	if (d->handle && d->api.Close)
		d->api.Close(d->handle);
	d->handle = NULL;
}

static void d3xx_finish(struct pvla_d3xx **dp)
{
	if (!dp || !*dp)
		return;
	d3xx_release(*dp);
	g_free(*dp);
	*dp = NULL;
}

/* Linux D3XX: URB/stream size before FT_Create (FTDI streamer). */
static int d3xx_set_transfer_params(struct pvla_d3xx_api *api)
{
	struct pvla_xfer_conf conf;
	unsigned i;
	pvla_status st;

	memset(&conf, 0, sizeof(conf));
	conf.wStructSize = (uint16_t)sizeof(conf);
	conf.pipe[0].fNonThreadSafeTransfer = 1;
	conf.pipe[0].bURBCount = 8;
	conf.pipe[0].wURBBufferCount = 16;
	conf.pipe[0].dwURBBufferSize = PVLA_CHUNK_BYTES;
	conf.pipe[1].fNonThreadSafeTransfer = 1;
	sr_info("FT_SetTransferParams before FT_Create, conf %zu bytes, URB %u.",
		sizeof(conf), PVLA_CHUNK_BYTES);
	st = api->SetTransferParams(&conf, 0);
	if (st != PVLA_FT_OK) {
		sr_err("FT_SetTransferParams fifo 0 status %u.", (unsigned)st);
		return SR_ERR;
	}
	for (i = 1; i < 4; i++) {
		st = api->SetTransferParams(&conf, i);
		if (st != PVLA_FT_OK)
			sr_warn("FT_SetTransferParams fifo %u status %u.",
				i, (unsigned)st);
	}
	return SR_OK;
}

static int d3xx_open(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	struct pvla_d3xx *d;
	pvla_status st;
	unsigned int i;

	if (devc->d3xx)
		return SR_OK;
	if (d3xx_ensure() != SR_OK)
		return SR_ERR;

	d = g_malloc0(sizeof(*d));
	d->api = d3xx_shared;
	d->chunk_bytes = PVLA_CHUNK_BYTES;
	if (d3xx_set_transfer_params(&d->api) != SR_OK) {
		g_free(d);
		return SR_ERR;
	}
	st = d->api.Create((void *)(uintptr_t)0, PVLA_FT_OPEN_BY_INDEX, &d->handle);
	if (st != PVLA_FT_OK || !d->handle) {
		sr_err("FT_Create failed (%u) flags 0x%x.",
		       (unsigned)st, PVLA_FT_OPEN_BY_INDEX);
		g_free(d);
		return SR_ERR;
	}
	/* Infinite IN timeout like FTDI streamer; poll GetOverlappedResult. */
	d->api.SetPipeTimeout(d->handle, PVLA_PIPE_IN, 0);
	st = d->api.SetStreamPipe(d->handle, 0, 1, 0, d->chunk_bytes);
	if (st != PVLA_FT_OK) {
		sr_err("FT_SetStreamPipe %u bytes failed (%u).",
		       d->chunk_bytes, (unsigned)st);
		d3xx_release(d);
		g_free(d);
		return SR_ERR;
	}
	d->stream_on = 1;

	for (i = 0; i < PVLA_NFLIGHT; i++) {
		d->urb[i] = g_malloc(d->chunk_bytes);
		memset(d->ov[i], 0, sizeof(d->ov[i]));
		if (d->api.InitializeOverlapped(d->handle, d->ov[i]) != PVLA_FT_OK) {
			sr_err("FT_InitializeOverlapped %u failed.", i);
			d3xx_release(d);
			g_free(d);
			return SR_ERR;
		}
		d->ov_inited[i] = 1;
	}

	devc->d3xx = d;
	devc->use_d3xx = 1;
	sr_info("Opened PVLA via D3XX overlapped IN, %u KiB × %d (OPEN_BY_INDEX 0x%x).",
		d->chunk_bytes / 1024, PVLA_NFLIGHT, PVLA_FT_OPEN_BY_INDEX);
	return SR_OK;
}

static int libusb_open_match(struct sr_dev_inst *sdi)
{
	struct sr_dev_driver *di = sdi->driver;
	struct drv_context *drvc = di->context;
	struct sr_usb_dev_inst *usb = sdi->conn;
	libusb_device **devlist;
	struct libusb_device_descriptor des;
	int i, n, rc;

	n = libusb_get_device_list(drvc->sr_ctx->libusb_ctx, &devlist);
	if (n < 0)
		return SR_ERR;

	for (i = 0; i < n; i++) {
		if (libusb_get_device_descriptor(devlist[i], &des) != 0)
			continue;
		if (des.idVendor != PVLA_VID || des.idProduct != PVLA_PID)
			continue;
		if (libusb_get_bus_number(devlist[i]) != usb->bus)
			continue;
		if (libusb_get_device_address(devlist[i]) != usb->address)
			continue;
		rc = libusb_open(devlist[i], &usb->devhdl);
		libusb_free_device_list(devlist, 1);
		if (rc != 0) {
			sr_err("libusb_open: %s.", libusb_error_name(rc));
			return SR_ERR;
		}
		libusb_set_auto_detach_kernel_driver(usb->devhdl, 1);
		rc = libusb_claim_interface(usb->devhdl, PVLA_USB_IFACE_COMM);
		if (rc != 0) {
			sr_err("claim IF0: %s.", libusb_error_name(rc));
			libusb_close(usb->devhdl);
			usb->devhdl = NULL;
			return SR_ERR;
		}
		rc = libusb_claim_interface(usb->devhdl, PVLA_USB_IFACE_DATA);
		if (rc != 0) {
			sr_err("claim IF1: %s.", libusb_error_name(rc));
			libusb_release_interface(usb->devhdl, PVLA_USB_IFACE_COMM);
			libusb_close(usb->devhdl);
			usb->devhdl = NULL;
			return SR_ERR;
		}
		return SR_OK;
	}
	libusb_free_device_list(devlist, 1);
	return SR_ERR;
}

SR_PRIV int pvla_dev_open(struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;

	if (d3xx_open(sdi) == SR_OK)
		return SR_OK;
	sr_info("D3XX open failed; using libusb 4 KiB session IN.");
	devc->use_d3xx = 0;
	return libusb_open_match(sdi);
}

SR_PRIV int pvla_dev_close(struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	struct sr_usb_dev_inst *usb = sdi->conn;

	if (devc->acquisition_running || devc->submitted)
		pvla_acquisition_stop(sdi);
	else
		pvla_abort_acquisition(sdi);
	if (devc->d3xx)
		d3xx_finish(&devc->d3xx);
	/* D3XX Close already ran; skip libusb_close (D3XX owned that ctx). */
	if (!devc->use_d3xx && usb && usb->devhdl) {
		libusb_release_interface(usb->devhdl, PVLA_USB_IFACE_DATA);
		libusb_release_interface(usb->devhdl, PVLA_USB_IFACE_COMM);
		libusb_close(usb->devhdl);
		usb->devhdl = NULL;
	}
	return SR_OK;
}

static void check_limit(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;

	/* Never stop here: pvla_acquisition_stop → libusb_cancel_transfer
	 * from usb_transfer_cb SIGABRT usbi_mutex_lock. usb_poll / d3xx_poll
	 * stop after the callback returns. */
	if (devc->limit_samples && devc->samples_sent >= devc->limit_samples)
		devc->stop_pending = 1;
}

static int d3xx_start_async(struct pvla_d3xx *d, unsigned slot)
{
	pvla_dword dummy = 0;
	pvla_status st;

	st = d->api.ReadPipeAsync(d->handle, PVLA_FIFO_CH0, d->urb[slot],
				  d->chunk_bytes, &dummy, d->ov[slot]);
	if (st != PVLA_FT_OK && !d3xx_status_wait(st)) {
		d->urb_error = 1;
		sr_err("FT_ReadPipeAsync slot %u status %u (chunk %u).",
		       slot, (unsigned)st, d->chunk_bytes);
		return SR_ERR;
	}
	d->active[slot] = 1;
	return SR_OK;
}

/* Runs after d3xx_poll returns. Never call pvla_acquisition_stop from poll. */
static int d3xx_deferred_stop(int fd, int revents, void *cb_data)
{
	struct sr_dev_inst *sdi = cb_data;
	struct dev_context *devc = sdi->priv;

	(void)fd;
	(void)revents;
	devc->stop_scheduled = 0;
	pvla_acquisition_stop(sdi);
	return FALSE;
}

static void d3xx_schedule_stop(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;

	if (devc->stop_scheduled)
		return;
	devc->stop_scheduled = 1;
	sr_session_source_add(sdi->session, PVLA_D3XX_STOP_FD, 0, 0,
			      d3xx_deferred_stop, (void *)sdi);
}

static int d3xx_poll(int fd, int revents, void *cb_data)
{
	const struct sr_dev_inst *sdi = cb_data;
	struct dev_context *devc = sdi->priv;
	struct pvla_d3xx *d;
	unsigned int i;
	pvla_dword got;
	pvla_status st;

	(void)fd;
	(void)revents;

	if (!devc->acquisition_running)
		return TRUE;
	d = devc->d3xx;
	if (!d)
		return FALSE;

	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (!d->active[i])
			continue;
		got = 0;
		st = d->api.GetOverlappedResult(d->handle, d->ov[i], &got, 0);
		if (d3xx_status_wait(st))
			continue;
		d->active[i] = 0;
		if (st == PVLA_FT_OK && got) {
			send_logic(sdi, d->urb[i], got);
			check_limit(sdi);
		} else if (st != PVLA_FT_OK) {
			d->urb_error = 1;
			sr_err("FT_GetOverlappedResult slot %u status %u.",
			       i, (unsigned)st);
			devc->stop_pending = 1;
			continue;
		}
		if (devc->stop_pending)
			continue;
		if (devc->acquisition_running && d3xx_start_async(d, i) != SR_OK) {
			sr_err("FT_ReadPipeAsync re-queue failed.");
			devc->stop_pending = 1;
		}
	}
	if (devc->stop_pending)
		d3xx_schedule_stop(sdi);
	return TRUE;
}

static int usb_xfer_index(struct dev_context *devc, struct libusb_transfer *xfer)
{
	unsigned int i;

	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (devc->transfers[i] == xfer)
			return (int)i;
	}
	return -1;
}

static void urb_mark_inflight(struct dev_context *devc, int idx)
{
	if (idx < 0 || idx >= (int)PVLA_NFLIGHT)
		return;
	if (devc->inflight[idx])
		return;
	devc->inflight[idx] = 1;
	devc->submitted++;
}

static void urb_mark_idle(struct dev_context *devc, int idx)
{
	if (idx < 0 || idx >= (int)PVLA_NFLIGHT)
		return;
	if (!devc->inflight[idx])
		return;
	devc->inflight[idx] = 0;
	if (devc->submitted)
		devc->submitted--;
}

/* After cancel, wait for CANCELLED callbacks. Never call from usb_transfer_cb. */
static void drain_cancelled_urbs(struct sr_dev_inst *sdi)
{
	struct drv_context *drvc;
	struct dev_context *devc = sdi->priv;
	struct timeval tv;
	unsigned int spins = 0;

	if (!sdi->driver || !devc->submitted)
		return;
	drvc = sdi->driver->context;
	if (!drvc || !drvc->sr_ctx)
		return;
	while (devc->submitted > 0 && spins++ < 200) {
		tv.tv_sec = 0;
		tv.tv_usec = 1000;
		libusb_handle_events_timeout(drvc->sr_ctx->libusb_ctx, &tv);
	}
	if (devc->submitted)
		sr_warn("drain: %u URB(s) still inflight.", devc->submitted);
}

static void LIBUSB_CALL usb_transfer_cb(struct libusb_transfer *xfer)
{
	struct sr_dev_inst *sdi = xfer->user_data;
	struct dev_context *devc;
	int idx, rc;

	if (!sdi)
		return;
	devc = sdi->priv;
	idx = usb_xfer_index(devc, xfer);

	if (xfer->status == LIBUSB_TRANSFER_COMPLETED && xfer->actual_length > 0) {
		send_logic(sdi, xfer->buffer, (size_t)xfer->actual_length);
		check_limit(sdi);
	} else if (xfer->status != LIBUSB_TRANSFER_CANCELLED &&
		   xfer->status != LIBUSB_TRANSFER_COMPLETED) {
		sr_dbg("IN URB status %s.", libusb_error_name(xfer->status));
	}

	/* Never pvla_acquisition_stop / session_list / cancel / free here
	 * (usbi_mutex_lock SIGABRT). */
	if (xfer->status == LIBUSB_TRANSFER_CANCELLED) {
		urb_mark_idle(devc, idx);
		return;
	}
	if (!devc->acquisition_running || devc->stop_pending) {
		urb_mark_idle(devc, idx);
		return;
	}

	if (xfer->status == LIBUSB_TRANSFER_TIMED_OUT) {
		/* Session still armed; resubmit the same IN. */
		rc = libusb_submit_transfer(xfer);
		if (rc != 0) {
			sr_err("re-submit IN after timeout: %s.",
			       libusb_error_name(rc));
			urb_mark_idle(devc, idx);
			devc->stop_pending = 1;
		}
		return;
	}

	if (xfer->status == LIBUSB_TRANSFER_COMPLETED) {
		urb_mark_idle(devc, idx);
		if (idx >= 0)
			devc->need_session[idx] = 1;
		return;
	}

	urb_mark_idle(devc, idx);
	devc->stop_pending = 1;
}

static int usb_poll(int fd, int revents, void *cb_data)
{
	struct timeval tv = { 0, 0 };
	const struct sr_dev_inst *sdi = cb_data;
	struct drv_context *drvc = sdi->driver->context;
	struct dev_context *devc = sdi->priv;
	unsigned int i;
	int rc;

	(void)fd;
	(void)revents;
	libusb_handle_events_timeout(drvc->sr_ctx->libusb_ctx, &tv);

	if (devc->stop_pending) {
		pvla_acquisition_stop((struct sr_dev_inst *)sdi);
		return TRUE;
	}
	if (!devc->acquisition_running)
		return TRUE;

	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (!devc->need_session[i] || !devc->transfers[i])
			continue;
		if (session_list((struct sr_dev_inst *)sdi, PVLA_PIPE_IN,
				 PVLA_CHUNK_BYTES) != SR_OK) {
			devc->stop_pending = 1;
			break;
		}
		devc->need_session[i] = 0;
		rc = libusb_submit_transfer(devc->transfers[i]);
		if (rc != 0) {
			sr_err("re-submit IN: %s.", libusb_error_name(rc));
			devc->stop_pending = 1;
			break;
		}
		urb_mark_inflight(devc, (int)i);
	}
	if (devc->stop_pending)
		pvla_acquisition_stop((struct sr_dev_inst *)sdi);
	return TRUE;
}

SR_PRIV void pvla_abort_acquisition(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	unsigned int i;

	if (!devc)
		return;
	devc->acquisition_running = 0;
	/* No AbortPipe/FT_Close here. Drain+Close after SR_DF_END, not abort. */
	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (devc->transfers[i] && devc->inflight[i])
			libusb_cancel_transfer(devc->transfers[i]);
	}
}

static void free_usb_urbs(struct dev_context *devc)
{
	unsigned int i;

	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (devc->transfers[i]) {
			libusb_free_transfer(devc->transfers[i]);
			devc->transfers[i] = NULL;
		}
		g_free(devc->usb_buf[i]);
		devc->usb_buf[i] = NULL;
		devc->inflight[i] = 0;
		devc->need_session[i] = 0;
	}
	devc->submitted = 0;
}

SR_PRIV int pvla_acquisition_start(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	struct drv_context *drvc = sdi->driver->context;
	struct sr_usb_dev_inst *usb = sdi->conn;
	unsigned int i;
	int rc;

	/* PulseView keeps the session after Stop (no close). Re-open D3XX. */
	if (devc->use_d3xx && !devc->d3xx) {
		sr_info("Re-opening D3XX after Stop.");
		if (d3xx_open(sdi) != SR_OK) {
			sr_err("D3XX re-open after Stop failed.");
			return SR_ERR;
		}
	}

	devc->samples_sent = 0;
	devc->acquisition_running = 1;
	devc->stop_pending = 0;
	devc->stop_scheduled = 0;
	devc->submitted = 0;
	memset(devc->need_session, 0, sizeof(devc->need_session));
	memset(devc->inflight, 0, sizeof(devc->inflight));
	std_session_send_df_header(sdi);

	if (devc->use_d3xx && devc->d3xx) {
		for (i = 0; i < PVLA_NFLIGHT; i++) {
			if (d3xx_start_async(devc->d3xx, i) != SR_OK) {
				sr_err("FT_ReadPipeAsync start failed on slot %u.", i);
				/* No AbortPipe: D3XX libusb thread SIGABRT usbi_mutex_lock. */
				devc->acquisition_running = 0;
				std_session_send_df_end(sdi);
				return SR_ERR;
			}
		}
		sr_session_source_add(sdi->session, PVLA_D3XX_POLL_FD, 0, 10,
				      d3xx_poll, (void *)sdi);
		return SR_OK;
	}

	if (!usb || !usb->devhdl) {
		sr_err("No USB handle for libusb acquire.");
		devc->acquisition_running = 0;
		std_session_send_df_end(sdi);
		return SR_ERR;
	}

	for (i = 0; i < PVLA_NFLIGHT; i++) {
		if (session_list((struct sr_dev_inst *)sdi, PVLA_PIPE_IN,
				 PVLA_CHUNK_BYTES) != SR_OK) {
			pvla_abort_acquisition(sdi);
			drain_cancelled_urbs((struct sr_dev_inst *)sdi);
			free_usb_urbs(devc);
			std_session_send_df_end(sdi);
			return SR_ERR;
		}
		devc->usb_buf[i] = g_malloc(PVLA_CHUNK_BYTES);
		devc->transfers[i] = libusb_alloc_transfer(0);
		libusb_fill_bulk_transfer(devc->transfers[i], usb->devhdl,
					  PVLA_PIPE_IN, devc->usb_buf[i],
					  PVLA_CHUNK_BYTES, usb_transfer_cb,
					  (void *)sdi, 1000);
		rc = libusb_submit_transfer(devc->transfers[i]);
		if (rc != 0) {
			sr_err("submit IN: %s.", libusb_error_name(rc));
			pvla_abort_acquisition(sdi);
			drain_cancelled_urbs((struct sr_dev_inst *)sdi);
			free_usb_urbs(devc);
			std_session_send_df_end(sdi);
			return SR_ERR;
		}
		urb_mark_inflight(devc, (int)i);
	}
	usb_source_add(sdi->session, drvc->sr_ctx, 100, usb_poll, (void *)sdi);
	return SR_OK;
}

SR_PRIV int pvla_acquisition_stop(struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	struct drv_context *drvc = sdi->driver->context;
	int was_running = devc->acquisition_running;

	devc->stop_pending = 1;
	pvla_abort_acquisition(sdi);
	if (!devc->use_d3xx)
		drain_cancelled_urbs(sdi);
	if (was_running && sdi->session) {
		if (devc->use_d3xx) {
			sr_session_source_remove(sdi->session, PVLA_D3XX_POLL_FD);
			if (devc->stop_scheduled)
				sr_session_source_remove(sdi->session,
							 PVLA_D3XX_STOP_FD);
		} else
			usb_source_remove(sdi->session, drvc->sr_ctx);
		std_session_send_df_end(sdi);
	}
	/* After SR_DF_END / session Stopped, before hwdriver cleanup/libusb_exit. */
	if (devc->use_d3xx && devc->d3xx)
		d3xx_finish(&devc->d3xx);
	if (!devc->use_d3xx)
		free_usb_urbs(devc);
	devc->stop_pending = 0;
	return SR_OK;
}
