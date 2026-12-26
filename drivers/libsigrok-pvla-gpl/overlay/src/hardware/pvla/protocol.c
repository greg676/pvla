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
	pvla_status (*WritePipeEx)(void *h, unsigned char pipe, unsigned char *buf,
			pvla_dword len, pvla_dword *got, pvla_dword timeout);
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
	PVLA_DLSYM(WritePipeEx, "FT_WritePipeEx");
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

static void send_logic(const struct sr_dev_inst *sdi, const uint16_t *samples,
		       size_t n_samples)
{
	struct sr_datafeed_packet packet;
	struct sr_datafeed_logic logic;
	struct dev_context *devc;
	size_t n;

	devc = sdi->priv;
	if (!samples || !n_samples)
		return;

	n = n_samples;
	if (devc->limit_samples &&
	    devc->samples_sent + n > devc->limit_samples)
		n = (size_t)(devc->limit_samples - devc->samples_sent);

	if (!n)
		return;

	packet.type = SR_DF_LOGIC;
	packet.payload = &logic;
	logic.length = n * sizeof(uint16_t);
	logic.unitsize = sizeof(uint16_t);
	logic.data = (void *)samples;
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
	/* Unwedge IN/OUT after a bounded dump or user Stop. After poll. */
	if (d->handle && d->api.AbortPipe) {
		sr_info("D3XX AbortPipe IN/OUT before Close.");
		d->api.AbortPipe(d->handle, PVLA_PIPE_IN);
		d->api.AbortPipe(d->handle, PVLA_PIPE_OUT);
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
	/* Bounded dump: timed WritePipeEx/ReadPipeEx, no stream URBs. */
	d->api.SetPipeTimeout(d->handle, PVLA_PIPE_OUT, 1000);
	d->api.SetPipeTimeout(d->handle, PVLA_PIPE_IN, 200);
	d->stream_on = 0;

	devc->d3xx = d;
	devc->use_d3xx = 1;
	sr_info("Opened PVLA via D3XX sync IN/OUT (OPEN_BY_INDEX 0x%x).",
		PVLA_FT_OPEN_BY_INDEX);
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

#define PVLA_IN_TIMEOUT_MS	100
#define PVLA_DUMP_IDLE_US	250000

static void send_trigger(const struct sr_dev_inst *sdi)
{
	struct sr_datafeed_packet packet;

	memset(&packet, 0, sizeof(packet));
	packet.type = SR_DF_TRIGGER;
	sr_session_send(sdi, &packet);
}

static int recipe_path(char *out, size_t out_len)
{
	const char *env, *xdg, *home;

	env = getenv("PVLA_TRIGGER_RECIPE");
	if (env && env[0]) {
		snprintf(out, out_len, "%s", env);
		return 0;
	}
	xdg = getenv("XDG_DATA_HOME");
	home = getenv("HOME");
	if (xdg && xdg[0])
		snprintf(out, out_len, "%s/pulseview/pvla-trigger-recipe.json", xdg);
	else if (home && home[0])
		snprintf(out, out_len, "%s/.local/share/pulseview/pvla-trigger-recipe.json",
			 home);
	else
		return -1;
	return 0;
}

static int load_recipe_cfg(struct pvla_cfg *cfg)
{
	char path[512];
	gchar *json = NULL;
	int used = 0;

	if (recipe_path(path, sizeof(path)) != 0)
		return 0;
	if (!g_file_get_contents(path, &json, NULL, NULL) || !json)
		return 0;
	pvla_cfg_from_recipe_json(json, cfg, &used);
	g_free(json);
	return used;
}

static int cfg_from_session_trigger(const struct sr_dev_inst *sdi, struct pvla_cfg *cfg)
{
	struct sr_trigger *trigger;
	GSList *ls, *lm;
	int n = 0;

	if (!sdi->session)
		return 0;
	trigger = sr_session_trigger_get(sdi->session);
	if (!trigger || !trigger->stages)
		return 0;
	for (ls = trigger->stages; ls && n < PVLA_WIRE_MAX_STAGES; ls = ls->next) {
		struct sr_trigger_stage *stage = ls->data;
		int ch[PVLA_WIRE_CHANNELS];
		int match[PVLA_WIRE_CHANNELS];
		int m = 0;
		int any = 0;

		if (!stage)
			continue;
		for (lm = stage->matches; lm && m < PVLA_WIRE_CHANNELS; lm = lm->next) {
			struct sr_trigger_match *tm = lm->data;

			if (!tm || !tm->match || !tm->channel || !tm->channel->enabled)
				continue;
			if (tm->channel->index < 0 ||
			    tm->channel->index >= PVLA_NUM_CHANNELS)
				continue;
			ch[m] = tm->channel->index;
			match[m] = tm->match;
			m++;
			any = 1;
		}
		if (!any)
			continue;
		if (pvla_stage_from_sr_matches(&cfg->stages[n], ch, match, m) != 0)
			return -1;
		n++;
	}
	if (n < 1)
		return 0;
	cfg->n_stages = n;
	cfg->immediate = 0;
	return n;
}

static void apply_recipe_pulses(struct pvla_cfg *cfg, const struct pvla_cfg *recipe)
{
	int i, n;

	if (!cfg || !recipe)
		return;
	n = cfg->n_stages;
	if (n > recipe->n_stages)
		n = recipe->n_stages;
	for (i = 0; i < n; i++) {
		cfg->stages[i].pulse_min = recipe->stages[i].pulse_min;
		cfg->stages[i].pulse_max = recipe->stages[i].pulse_max;
	}
}

static int build_capture_cfg(const struct sr_dev_inst *sdi, struct pvla_cfg *cfg)
{
	struct dev_context *devc = sdi->priv;
	struct pvla_cfg recipe;
	int recipe_used, trig_n;
	uint8_t pattern = 0;
	int i;

	pvla_cfg_clear(cfg);
	pvla_mode_for_samplerate(devc->cur_samplerate, &cfg->width_mode, &cfg->rate_div);
	devc->width_mode = cfg->width_mode;
	devc->rate_div = cfg->rate_div;
	cfg->pct = (int)devc->capture_ratio;
	pvla_window_from_ratio_mode(devc->limit_samples, cfg->pct, cfg->width_mode,
				    &cfg->pretrig, &cfg->posttrig);

	pvla_cfg_clear(&recipe);
	recipe_used = load_recipe_cfg(&recipe);
	if (recipe_used)
		cfg->pct = recipe.pct;
	pvla_window_from_ratio_mode(devc->limit_samples, cfg->pct, cfg->width_mode,
				    &cfg->pretrig, &cfg->posttrig);

	trig_n = cfg_from_session_trigger(sdi, cfg);
	if (trig_n < 0)
		return SR_ERR_ARG;
	if (trig_n > 0) {
		if (recipe_used)
			apply_recipe_pulses(cfg, &recipe);
	} else if (recipe_used) {
		cfg->n_stages = recipe.n_stages;
		cfg->immediate = recipe.immediate;
		memcpy(cfg->stages, recipe.stages, sizeof(cfg->stages));
	} else {
		/* No PulseView trigger and no recipe: fire on the first sample. */
		cfg->immediate = 1;
		cfg->n_stages = 0;
	}

	if (!cfg->immediate) {
		for (i = 0; i < 8; i++) {
			if (cfg->stages[0].levels[i] == PVLA_LEVEL_HIGH)
				pattern |= (uint8_t)(1u << i);
		}
	}
	if (cfg->immediate) {
		uint32_t max_post = pvla_max_samples_for_width(cfg->width_mode)
			- pvla_spw_for_width(cfg->width_mode);
		/*
		 * Immediate mode: the FPGA dumps no pre-trigger samples
		 * (window = trigger word + post). Ask for the whole requested
		 * sample count after the trigger so --samples is delivered.
		 */
		cfg->pretrig = 0;
		if (devc->limit_samples) {
			cfg->posttrig = (devc->limit_samples > max_post) ?
				max_post : (uint32_t)devc->limit_samples;
		}
	}
	devc->pretrig = cfg->pretrig;
	devc->dump_need = pvla_dump_bytes_mode(cfg->pretrig, cfg->posttrig, cfg->width_mode);
	/* FPGA pads the dump tail up to the next 4 KiB FT601 block. */
	devc->dump_wire = devc->use_d3xx ?
		((devc->dump_need + PVLA_CHUNK_BYTES - 1u) & ~(uint32_t)(PVLA_CHUNK_BYTES - 1u)) :
		devc->dump_need;
	if (devc->dump_wire < devc->dump_need)
		devc->dump_wire = devc->dump_need;
	sr_info("CFG stages=%d immediate=%d pct=%d pre=%u post=%u dump=%u pattern=0x%02x.",
		cfg->n_stages, cfg->immediate, cfg->pct,
		cfg->pretrig, cfg->posttrig, devc->dump_need, pattern);
	return SR_OK;
}

static int pvla_usb_write(const struct sr_dev_inst *sdi,
			  const uint8_t *buf, int len)
{
	struct dev_context *devc = sdi->priv;
	struct sr_usb_dev_inst *usb = sdi->conn;
	int got = 0, rc;

	if (devc->use_d3xx && devc->d3xx) {
		pvla_dword xferred = 0;
		pvla_status st;

		st = devc->d3xx->api.WritePipeEx(devc->d3xx->handle, PVLA_FIFO_CH0,
						 (unsigned char *)buf, (pvla_dword)len,
						 &xferred, 1000);
		if (st != PVLA_FT_OK || (int)xferred != len) {
			sr_err("FT_WritePipeEx %d bytes status %u got %u.",
			       len, (unsigned)st, (unsigned)xferred);
			return SR_ERR;
		}
		return SR_OK;
	}
	if (!usb || !usb->devhdl)
		return SR_ERR;
	if (session_list((struct sr_dev_inst *)sdi, PVLA_PIPE_OUT, (uint32_t)len) != SR_OK)
		return SR_ERR;
	rc = libusb_bulk_transfer(usb->devhdl, PVLA_PIPE_OUT,
				  (unsigned char *)buf, len, &got, 1000);
	if (rc != 0 || got != len) {
		sr_err("libusb OUT %d: %s got %d.", len, libusb_error_name(rc), got);
		return SR_ERR;
	}
	return SR_OK;
}

static int pvla_usb_read(const struct sr_dev_inst *sdi,
			 uint8_t *buf, int len, int timeout_ms, int *got_out)
{
	struct dev_context *devc = sdi->priv;
	struct sr_usb_dev_inst *usb = sdi->conn;
	int got = 0, rc;

	if (got_out)
		*got_out = 0;
	if (devc->use_d3xx && devc->d3xx) {
		pvla_dword xferred = 0;
		pvla_status st;
		int n = 0;

		if (len <= 0)
			return SR_OK;
		/* Serve bytes already pulled by an earlier 4 KiB read. */
		if (devc->rx_len > devc->rx_off) {
			n = (int)(devc->rx_len - devc->rx_off);
			if (n > len)
				n = len;
			memcpy(buf, devc->rx_buf + devc->rx_off, (size_t)n);
			devc->rx_off += (uint32_t)n;
			if (devc->rx_off >= devc->rx_len)
				devc->rx_off = devc->rx_len = 0;
			if (got_out)
				*got_out = n;
			return SR_OK;
		}
		if (len >= PVLA_CHUNK_BYTES) {
			st = devc->d3xx->api.ReadPipeEx(devc->d3xx->handle, PVLA_FIFO_CH0,
							buf, (pvla_dword)len, &xferred,
							(pvla_dword)timeout_ms);
			if (xferred && got_out)
				*got_out = (int)xferred;
			if (st != PVLA_FT_OK && xferred == 0)
				return SR_OK;	/* timeout / idle while waiting for trigger */
			return SR_OK;
		}
		/*
		 * Jetson D3XX returns nothing for IN requests smaller than the
		 * 4 KiB FT601 transaction (QUERY status is 16 bytes). Always pull
		 * a full 4 KiB chunk and keep the unused tail for the next read.
		 */
		st = devc->d3xx->api.ReadPipeEx(devc->d3xx->handle, PVLA_FIFO_CH0,
						devc->rx_buf, PVLA_CHUNK_BYTES, &xferred,
						(pvla_dword)timeout_ms);
		if (xferred == 0) {
			(void)st;
			return SR_OK;
		}
		devc->rx_off = 0;
		devc->rx_len = (uint32_t)xferred;
		n = (int)devc->rx_len;
		if (n > len)
			n = len;
		memcpy(buf, devc->rx_buf, (size_t)n);
		devc->rx_off = (uint32_t)n;
		if (devc->rx_off >= devc->rx_len)
			devc->rx_off = devc->rx_len = 0;
		if (got_out)
			*got_out = n;
		return SR_OK;
	}
	if (!usb || !usb->devhdl)
		return SR_ERR;
	if (session_list((struct sr_dev_inst *)sdi, PVLA_PIPE_IN, (uint32_t)len) != SR_OK)
		return SR_ERR;
	rc = libusb_bulk_transfer(usb->devhdl, PVLA_PIPE_IN, buf, len, &got, timeout_ms);
	if (got > 0 && got_out)
		*got_out = got;
	if (rc == LIBUSB_ERROR_TIMEOUT)
		return SR_OK;
	if (rc != 0) {
		sr_err("libusb IN: %s.", libusb_error_name(rc));
		return SR_ERR;
	}
	return SR_OK;
}

static int pvla_query_status(const struct sr_dev_inst *sdi, struct pvla_status *st)
{
	struct dev_context *devc = sdi->priv;
	uint8_t cmd[4];
	uint8_t raw[PVLA_WIRE_STATUS_BYTES];
	int got = 0, spins;

	pvla_pack_out_cmd(cmd, PVLA_CMD_QUERY, 0, 0);
	if (pvla_usb_write(sdi, cmd, 4) != SR_OK)
		return SR_ERR;
	memset(raw, 0, sizeof(raw));
	if (devc->use_d3xx && devc->d3xx) {
		/*
		 * The FT601 releases IN data to the host only in full 4 KiB
		 * blocks, so the FPGA pads each 16-byte QUERY status reply
		 * with zeros up to 4 KiB. Read the whole block, keep the 16
		 * status bytes, and drop the padding so none of it leaks
		 * into the next dump.
		 */
		uint8_t blk[PVLA_CHUNK_BYTES];
		int n = 0;

		devc->rx_len = devc->rx_off = 0;
		for (spins = 0; spins < 20 && n == 0; spins++) {
			if (pvla_usb_read(sdi, blk, PVLA_CHUNK_BYTES, 200, &n) != SR_OK)
				return SR_ERR;
		}
		devc->rx_len = devc->rx_off = 0;
		if (n < PVLA_WIRE_STATUS_BYTES) {
			sr_err("QUERY status short read %d.", n);
			return SR_ERR;
		}
		sr_dbg("QUERY status block %d bytes.", n);
		memcpy(raw, blk, PVLA_WIRE_STATUS_BYTES);
		return pvla_unpack_status_bytes(raw, PVLA_WIRE_STATUS_BYTES, st) == 0 ? SR_OK : SR_ERR;
	}
	for (spins = 0; spins < 20 && got < PVLA_WIRE_STATUS_BYTES; spins++) {
		int n = 0;

		if (pvla_usb_read(sdi, raw + got, PVLA_WIRE_STATUS_BYTES - got,
				  200, &n) != SR_OK)
			return SR_ERR;
		got += n;
	}
	if (got < PVLA_WIRE_STATUS_BYTES) {
		sr_err("QUERY status short read %d.", got);
		return SR_ERR;
	}
	return pvla_unpack_status_bytes(raw, (size_t)got, st) == 0 ? SR_OK : SR_ERR;
}

static int pvla_send_abort_query(const struct sr_dev_inst *sdi)
{
	uint8_t cmd[4];
	struct pvla_status st;

	pvla_pack_out_cmd(cmd, PVLA_CMD_ABORT, 0, 0);
	if (pvla_usb_write(sdi, cmd, 4) != SR_OK)
		sr_warn("ABORT OUT failed.");
	if (pvla_query_status(sdi, &st) != SR_OK)
		sr_warn("QUERY after ABORT failed.");
	else
		sr_info("ABORT status locked=%d dumped=%d trig=%u.",
			st.locked, st.dumped, st.trigger_index);
	return SR_OK;
}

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

static void deliver_capture(const struct sr_dev_inst *sdi, const struct pvla_status *st)
{
	struct dev_context *devc = sdi->priv;
	uint32_t n_bytes, n_samples, idx;
	size_t max_samp;
	uint16_t *samples;
	int emit_trig = 0;

	if (devc->delivered)
		return;
	devc->delivered = 1;
	n_bytes = devc->dump_got;
	if (n_bytes > devc->dump_need)
		n_bytes = devc->dump_need;	/* drop the 4 KiB tail padding */
	if (!devc->dump_buf || n_bytes == 0)
		return;

	max_samp = (devc->width_mode == PVLA_WIDTH_4) ? (size_t)n_bytes * 2u :
		   (devc->width_mode == PVLA_WIDTH_16) ? (size_t)n_bytes / 2u :
		   (size_t)n_bytes;
	if (max_samp == 0)
		return;
	samples = g_malloc(max_samp * sizeof(uint16_t));
	n_samples = (uint32_t)pvla_unpack_samples_u16(devc->dump_buf, n_bytes,
						      devc->width_mode, samples, max_samp);
	if (devc->limit_samples && n_samples > devc->limit_samples)
		n_samples = (uint32_t)devc->limit_samples;
	if (n_samples == 0) {
		g_free(samples);
		return;
	}

	idx = 0;
	if (st && (st->locked || st->dumped)) {
		idx = pvla_clamp_trigger_index(st->trigger_index, n_samples, devc->pretrig);
		emit_trig = 1;
	}
	if (emit_trig && idx > 0)
		send_logic(sdi, samples, idx);
	if (emit_trig)
		send_trigger(sdi);
	if (!emit_trig || idx < n_samples)
		send_logic(sdi, samples + (emit_trig ? idx : 0),
			   emit_trig ? (n_samples - idx) : n_samples);
	g_free(samples);
}

static int capture_poll(int fd, int revents, void *cb_data)
{
	const struct sr_dev_inst *sdi = cb_data;
	struct dev_context *devc = sdi->priv;
	uint8_t chunk[PVLA_CHUNK_BYTES];
	int got = 0;
	int64_t now;
	struct pvla_status st;

	(void)fd;
	(void)revents;

	if (!devc->acquisition_running)
		return TRUE;
	if (devc->stop_pending) {
		d3xx_schedule_stop(sdi);
		return TRUE;
	}

	if (devc->dump_got < devc->dump_wire) {
		uint32_t want = devc->dump_wire - devc->dump_got;

		if (want > PVLA_CHUNK_BYTES)
			want = PVLA_CHUNK_BYTES;
		if (pvla_usb_read(sdi, chunk, (int)want, PVLA_IN_TIMEOUT_MS, &got) != SR_OK) {
			devc->stop_pending = 1;
			d3xx_schedule_stop(sdi);
			return TRUE;
		}
		if (got > 0) {
			if (devc->dump_got + (uint32_t)got > devc->dump_wire)
				got = (int)(devc->dump_wire - devc->dump_got);
			memcpy(devc->dump_buf + devc->dump_got, chunk, (size_t)got);
			devc->dump_got += (uint32_t)got;
			devc->last_rx_us = g_get_monotonic_time();
		}
	}

	now = g_get_monotonic_time();
	if (devc->dump_got >= devc->dump_wire ||
	    (devc->dump_got > 0 && devc->last_rx_us &&
	     (now - devc->last_rx_us) >= PVLA_DUMP_IDLE_US)) {
		memset(&st, 0, sizeof(st));
		if (pvla_query_status(sdi, &st) != SR_OK)
			sr_warn("QUERY after dump failed.");
		else
			sr_info("status locked=%d dumped=%d ovf=%u drop=%u trig=%u dump=%u.",
				st.locked, st.dumped, st.overflow_cnt, st.drop_cnt,
				st.trigger_index, devc->dump_got);
		deliver_capture(sdi, &st);
		devc->stop_pending = 1;
		d3xx_schedule_stop(sdi);
	}
	return TRUE;
}

SR_PRIV void pvla_abort_acquisition(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;

	if (!devc)
		return;
	devc->acquisition_running = 0;
	/* FPGA ABORT is sent from acquisition_stop so the FT601 pipe stays clean. */
}

static void free_dump(struct dev_context *devc)
{
	g_free(devc->dump_buf);
	devc->dump_buf = NULL;
	devc->dump_got = 0;
	devc->dump_need = 0;
}

SR_PRIV int pvla_acquisition_start(const struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	struct drv_context *drvc = sdi->driver->context;
	struct pvla_cfg cfg;
	struct pvla_status st;
	uint8_t blob[PVLA_WIRE_CFG_MAX_BYTES];
	uint8_t arm[4];
	int nbytes;
	uint8_t pattern = 0;
	int i;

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
	devc->delivered = 0;
	devc->dump_got = 0;
	devc->last_rx_us = 0;
	devc->rx_len = 0;
	devc->rx_off = 0;
	free_dump(devc);

	if (build_capture_cfg(sdi, &cfg) != SR_OK) {
		devc->acquisition_running = 0;
		return SR_ERR;
	}
	devc->dump_buf = g_malloc(devc->dump_wire ? devc->dump_wire : 4);
	nbytes = pvla_pack_cfg(blob, sizeof(blob), &cfg);
	if (nbytes < 0) {
		sr_err("CFG pack failed.");
		free_dump(devc);
		devc->acquisition_running = 0;
		return SR_ERR;
	}

	std_session_send_df_header(sdi);

	/* Clear a leftover ARM/FILL from a previous Run/Stop. */
	pvla_send_abort_query(sdi);

	if (pvla_usb_write(sdi, blob, nbytes) != SR_OK) {
		pvla_send_abort_query(sdi);
		free_dump(devc);
		devc->acquisition_running = 0;
		std_session_send_df_end(sdi);
		return SR_ERR;
	}
	if (pvla_query_status(sdi, &st) != SR_OK)
		sr_warn("QUERY after CFG failed.");

	if (!cfg.immediate) {
		for (i = 0; i < 8; i++) {
			if (cfg.stages[0].levels[i] == PVLA_LEVEL_HIGH)
				pattern |= (uint8_t)(1u << i);
		}
	}
	pvla_pack_out_cmd(arm, PVLA_CMD_ARM, pattern, cfg.pct);
	if (pvla_usb_write(sdi, arm, 4) != SR_OK) {
		pvla_send_abort_query(sdi);
		free_dump(devc);
		devc->acquisition_running = 0;
		std_session_send_df_end(sdi);
		return SR_ERR;
	}

	if (devc->use_d3xx) {
		sr_session_source_add(sdi->session, PVLA_D3XX_POLL_FD, 0, 10,
				      capture_poll, (void *)sdi);
	} else {
		usb_source_add(sdi->session, drvc->sr_ctx, 50, capture_poll, (void *)sdi);
	}
	return SR_OK;
}

SR_PRIV int pvla_acquisition_stop(struct sr_dev_inst *sdi)
{
	struct dev_context *devc = sdi->priv;
	struct drv_context *drvc = sdi->driver->context;
	int was_running = devc->acquisition_running;

	devc->stop_pending = 1;
	pvla_abort_acquisition(sdi);
	if (was_running && (devc->d3xx || (sdi->conn)))
		pvla_send_abort_query(sdi);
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
	free_dump(devc);
	devc->stop_pending = 0;
	return SR_OK;
}
