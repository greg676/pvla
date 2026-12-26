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

#include "pvla_wire.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void put_u32le(uint8_t *p, uint32_t w)
{
	p[0] = (uint8_t)(w);
	p[1] = (uint8_t)(w >> 8);
	p[2] = (uint8_t)(w >> 16);
	p[3] = (uint8_t)(w >> 24);
}

static uint32_t get_u32le(const uint8_t *p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
	       ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static int clamp_pct(int pct)
{
	if (pct < 0)
		return 0;
	if (pct > 100)
		return 100;
	return pct;
}

void pvla_stage_clear(struct pvla_stage *st)
{
	int i;

	if (!st)
		return;
	memset(st, 0, sizeof(*st));
	for (i = 0; i < PVLA_WIRE_CHANNELS; i++) {
		st->levels[i] = PVLA_LEVEL_X;
		st->edges[i] = PVLA_EDGE_NONE;
	}
}

void pvla_cfg_clear(struct pvla_cfg *cfg)
{
	int i;

	if (!cfg)
		return;
	memset(cfg, 0, sizeof(*cfg));
	cfg->n_stages = 1;
	cfg->pct = 50;
	cfg->pretrig = 16384;
	cfg->posttrig = 2048;
	for (i = 0; i < PVLA_WIRE_MAX_STAGES; i++)
		pvla_stage_clear(&cfg->stages[i]);
}

void pvla_pack_out_cmd(uint8_t out[4], int opcode, int pattern, int pct)
{
	uint32_t word;

	pct = clamp_pct(pct);
	word = ((uint32_t)opcode & 0xffu)
		| (((uint32_t)pattern & 0xffu) << 8)
		| ((uint32_t)pct << 16)
		| ((uint32_t)PVLA_CMD_MAGIC << 24);
	put_u32le(out, word);
}

int pvla_cfg_word_count(int n_stages, int immediate)
{
	int n;

	if (immediate)
		return 3;
	n = n_stages;
	if (n < 1)
		n = 1;
	if (n > PVLA_WIRE_MAX_STAGES)
		n = PVLA_WIRE_MAX_STAGES;
	return 3 + 3 * n;
}

uint32_t pvla_encode_level_word(const uint8_t *levels, int n)
{
	uint32_t val = 0, care = 0;
	int i;

	if (n > PVLA_WIRE_CHANNELS)
		n = PVLA_WIRE_CHANNELS;
	for (i = 0; i < n; i++) {
		if (!levels || levels[i] == PVLA_LEVEL_X)
			continue;
		care |= 1u << i;
		if (levels[i] == PVLA_LEVEL_HIGH)
			val |= 1u << i;
	}
	return (val & 0xffffu) | ((care & 0xffffu) << 16);
}

uint32_t pvla_encode_edge_word(const uint8_t *edges, int n)
{
	uint32_t word = 0;
	int i;

	if (n > PVLA_WIRE_CHANNELS)
		n = PVLA_WIRE_CHANNELS;
	for (i = 0; i < n; i++)
		word |= ((uint32_t)(edges ? edges[i] : 0) & 0x3u) << (i * 2);
	return word;
}

int pvla_pack_cfg(uint8_t *out, size_t out_len, const struct pvla_cfg *cfg)
{
	uint32_t words[3 + 3 * PVLA_WIRE_MAX_STAGES];
	int n, i, nwords, pct;
	int immediate;

	if (!out || !cfg)
		return -1;
	immediate = cfg->immediate ? 1 : 0;
	n = immediate ? 0 : cfg->n_stages;
	if (!immediate) {
		if (n < 1)
			n = 1;
		if (n > PVLA_WIRE_MAX_STAGES)
			n = PVLA_WIRE_MAX_STAGES;
	}
	pct = clamp_pct(cfg->pct);
	nwords = pvla_cfg_word_count(n, immediate);
	if (out_len < (size_t)nwords * 4u)
		return -1;

	words[0] = PVLA_CMD_CFG
		| ((uint32_t)pct << 8)
		| (((uint32_t)cfg->width_mode & 0x3u) << 16)
		| (((uint32_t)cfg->rate_div & 0x3u) << 18)
		| ((immediate ? 1u : 0u) << 20)
		| (((uint32_t)n & 0x7u) << 21)
		| ((uint32_t)PVLA_CMD_MAGIC << 24);
	words[1] = cfg->pretrig;
	words[2] = cfg->posttrig;
	for (i = 0; i < n; i++) {
		const struct pvla_stage *st = &cfg->stages[i];

		words[3 + i * 3] = pvla_encode_level_word(st->levels, PVLA_WIRE_CHANNELS);
		words[4 + i * 3] = pvla_encode_edge_word(st->edges, PVLA_WIRE_CHANNELS);
		words[5 + i * 3] = (uint32_t)st->pulse_min | ((uint32_t)st->pulse_max << 16);
	}
	for (i = 0; i < nwords; i++)
		put_u32le(out + i * 4, words[i]);
	return nwords * 4;
}

int pvla_unpack_cfg_header(uint32_t word, int *pct, int *immediate, int *n_stages)
{
	if (((word >> 24) & 0xffu) != PVLA_CMD_MAGIC)
		return -1;
	if ((word & 0xffu) != PVLA_CMD_CFG)
		return -1;
	if (pct)
		*pct = (int)((word >> 8) & 0xffu);
	if (immediate)
		*immediate = (word & (1u << 20)) ? 1 : 0;
	if (n_stages)
		*n_stages = (int)((word >> 21) & 0x7u);
	return 0;
}

int pvla_unpack_status_words(const uint32_t *words, int nwords, struct pvla_status *st)
{
	uint32_t w0, idx;

	if (!words || nwords < 1 || !st)
		return -1;
	memset(st, 0, sizeof(*st));
	w0 = words[0];
	idx = (w0 >> 16) & 0xffffu;
	st->locked = (w0 & 1u) ? 1 : 0;
	st->overflow = (w0 & 2u) ? 1 : 0;
	st->dumped = (w0 & 4u) ? 1 : 0;
	st->will_arm = (w0 & 8u) ? 1 : 0;
	st->pattern = (uint8_t)((w0 >> 8) & 0xffu);
	st->lock_index = (idx == 0xffffu) ? -1 : (int)idx;
	st->overflow_cnt = (nwords > 1) ? words[1] : 0;
	st->drop_cnt = (nwords > 2) ? words[2] : 0;
	if (nwords > 3)
		st->trigger_index = words[3];
	else if (st->lock_index < 0)
		st->trigger_index = 0;
	else
		st->trigger_index = (uint32_t)st->lock_index;
	return 0;
}

int pvla_unpack_status_bytes(const uint8_t *buf, size_t len, struct pvla_status *st)
{
	uint32_t words[PVLA_WIRE_STATUS_WORDS];
	int n, i;

	if (!buf || len < 4)
		return -1;
	n = (int)(len / 4);
	if (n > PVLA_WIRE_STATUS_WORDS)
		n = PVLA_WIRE_STATUS_WORDS;
	for (i = 0; i < n; i++)
		words[i] = get_u32le(buf + i * 4);
	return pvla_unpack_status_words(words, n, st);
}

int pvla_unpack_cfg_mode(uint32_t word, int *width_mode, int *rate_div)
{
	if (((word >> 24) & 0xffu) != PVLA_CMD_MAGIC)
		return -1;
	if ((word & 0xffu) != PVLA_CMD_CFG)
		return -1;
	if (width_mode)
		*width_mode = (int)((word >> 16) & 0x3u);
	if (rate_div)
		*rate_div = (int)((word >> 18) & 0x3u);
	return 0;
}

uint32_t pvla_spw_for_width(int width_mode)
{
	if (width_mode == PVLA_WIDTH_4)
		return 8u;
	if (width_mode == PVLA_WIDTH_16)
		return 2u;
	return 4u;
}

uint32_t pvla_max_samples_for_width(int width_mode)
{
	return PVLA_BRAM_WORDS * pvla_spw_for_width(width_mode);
}

void pvla_mode_for_samplerate(uint64_t samplerate_hz, int *width_mode, int *rate_div)
{
	int wm = PVLA_WIDTH_8;
	int rd = 0;

	if (samplerate_hz >= 400000000ULL) {
		wm = PVLA_WIDTH_4;
		rd = 0;
	} else if (samplerate_hz >= 200000000ULL) {
		wm = PVLA_WIDTH_8;
		rd = 0;
	} else if (samplerate_hz >= 100000000ULL) {
		wm = PVLA_WIDTH_16;
		rd = 0;
	} else if (samplerate_hz >= 50000000ULL) {
		wm = PVLA_WIDTH_16;
		rd = 1;
	} else if (samplerate_hz >= 25000000ULL) {
		wm = PVLA_WIDTH_16;
		rd = 2;
	} else {
		wm = PVLA_WIDTH_16;
		rd = 3;
	}
	if (width_mode)
		*width_mode = wm;
	if (rate_div)
		*rate_div = rd;
}

void pvla_window_from_ratio_mode(uint64_t limit_samples, int pct, int width_mode,
				 uint32_t *pretrig, uint32_t *posttrig)
{
	uint64_t window, pre, post;
	uint32_t max_samp = pvla_max_samples_for_width(width_mode);

	pct = clamp_pct(pct);
	window = limit_samples ? limit_samples : PVLA_DEFAULT_WINDOW;
	if (window < 4)
		window = 4;
	if (window > max_samp)
		window = max_samp;
	pre = window * (uint64_t)pct / 100u;
	if (pre >= window)
		pre = window - 1;
	post = (window > pre + 1) ? (window - pre - 1) : 0;
	if (pretrig)
		*pretrig = (uint32_t)pre;
	if (posttrig)
		*posttrig = (uint32_t)post;
}

void pvla_window_from_ratio(uint64_t limit_samples, int pct,
			    uint32_t *pretrig, uint32_t *posttrig)
{
	pvla_window_from_ratio_mode(limit_samples, pct, PVLA_WIDTH_8, pretrig, posttrig);
}

uint32_t pvla_dump_bytes_mode(uint32_t pretrig, uint32_t posttrig, int width_mode)
{
	uint32_t spw = pvla_spw_for_width(width_mode);
	uint32_t pre_words = pretrig / spw;
	uint32_t post_words = (posttrig + spw - 1u) / spw;
	uint32_t window_words = pre_words + 1u + post_words;

	return window_words * 4u;
}

uint32_t pvla_dump_bytes(uint32_t pretrig, uint32_t posttrig)
{
	return pvla_dump_bytes_mode(pretrig, posttrig, PVLA_WIDTH_8);
}

size_t pvla_unpack_samples_u16(const uint8_t *raw, size_t raw_bytes, int width_mode,
			       uint16_t *out, size_t max_samples)
{
	size_t i, n = 0;

	if (!raw || !out || max_samples == 0)
		return 0;
	if (width_mode == PVLA_WIDTH_4) {
		for (i = 0; i < raw_bytes && n < max_samples; i++) {
			out[n++] = (uint16_t)(raw[i] & 0x0fu);
			if (n < max_samples)
				out[n++] = (uint16_t)((raw[i] >> 4) & 0x0fu);
		}
	} else if (width_mode == PVLA_WIDTH_16) {
		for (i = 0; i + 1 < raw_bytes && n < max_samples; i += 2)
			out[n++] = (uint16_t)raw[i] | ((uint16_t)raw[i + 1] << 8);
	} else {
		for (i = 0; i < raw_bytes && n < max_samples; i++)
			out[n++] = (uint16_t)raw[i];
	}
	return n;
}

uint32_t pvla_clamp_trigger_index(uint32_t hw_index, uint32_t n_samples,
				  uint32_t pretrig)
{
	if (n_samples == 0)
		return 0;
	if (hw_index < n_samples)
		return hw_index;
	/* Long wait: dump starts pretrig samples before the trigger. */
	if (pretrig < n_samples)
		return pretrig;
	return n_samples - 1u;
}

int pvla_map_sr_match(int match, uint8_t *level, uint8_t *edge)
{
	uint8_t lv = PVLA_LEVEL_X, ek = PVLA_EDGE_NONE;

	switch (match) {
	case PVLA_SR_TRIGGER_ZERO:
		lv = PVLA_LEVEL_LOW;
		break;
	case PVLA_SR_TRIGGER_ONE:
		lv = PVLA_LEVEL_HIGH;
		break;
	case PVLA_SR_TRIGGER_RISING:
		ek = PVLA_EDGE_RISE;
		break;
	case PVLA_SR_TRIGGER_FALLING:
		ek = PVLA_EDGE_FALL;
		break;
	case PVLA_SR_TRIGGER_EDGE:
		ek = PVLA_EDGE_BOTH;
		break;
	default:
		return -1;
	}
	if (level)
		*level = lv;
	if (edge)
		*edge = ek;
	return 0;
}

int pvla_stage_from_sr_matches(struct pvla_stage *st,
			       const int *channel_index, const int *match, int n)
{
	int i, ch;
	uint8_t lv, ek;

	if (!st)
		return -1;
	pvla_stage_clear(st);
	for (i = 0; i < n; i++) {
		ch = channel_index ? channel_index[i] : -1;
		if (ch < 0 || ch >= PVLA_WIRE_CHANNELS)
			continue;
		if (pvla_map_sr_match(match ? match[i] : 0, &lv, &ek) != 0)
			return -1;
		if (lv != PVLA_LEVEL_X)
			st->levels[ch] = lv;
		if (ek != PVLA_EDGE_NONE)
			st->edges[ch] = ek;
	}
	return 0;
}

int pvla_stage_from_pattern(struct pvla_stage *st, uint8_t pattern, int width)
{
	int i;

	if (!st)
		return -1;
	pvla_stage_clear(st);
	if (width < 1)
		width = 8;
	if (width > PVLA_WIRE_CHANNELS)
		width = PVLA_WIRE_CHANNELS;
	for (i = 0; i < width; i++)
		st->levels[i] = ((pattern >> i) & 1) ? PVLA_LEVEL_HIGH : PVLA_LEVEL_LOW;
	return 0;
}

int pvla_stage_from_ch_spec(struct pvla_stage *st, const char *spec)
{
	int i = 0;
	const char *p;

	if (!st || !spec)
		return -1;
	pvla_stage_clear(st);
	for (p = spec; *p && i < PVLA_WIRE_CHANNELS; p++) {
		char c = (char)tolower((unsigned char)*p);

		if (c == ',' || c == ' ' || c == '\t')
			continue;
		if (c == 'x' || c == '-') {
			st->levels[i] = PVLA_LEVEL_X;
			st->edges[i] = PVLA_EDGE_NONE;
		} else if (c == '0') {
			st->levels[i] = PVLA_LEVEL_LOW;
		} else if (c == '1') {
			st->levels[i] = PVLA_LEVEL_HIGH;
		} else if (c == 'r') {
			st->edges[i] = PVLA_EDGE_RISE;
		} else if (c == 'f') {
			st->edges[i] = PVLA_EDGE_FALL;
		} else if (c == 'e') {
			st->edges[i] = PVLA_EDGE_BOTH;
		} else {
			return -1;
		}
		i++;
	}
	return i > 0 ? 0 : -1;
}

static const char *skip_ws(const char *p)
{
	while (p && *p && isspace((unsigned char)*p))
		p++;
	return p;
}

static const char *find_key(const char *json, const char *key)
{
	char pat[64];
	const char *p;

	if (!json || !key)
		return NULL;
	snprintf(pat, sizeof(pat), "\"%s\"", key);
	p = json;
	while ((p = strstr(p, pat)) != NULL) {
		const char *q = skip_ws(p + strlen(pat));

		if (*q == ':')
			return skip_ws(q + 1);
		p += strlen(pat);
	}
	return NULL;
}

static int parse_json_int(const char *p, int *out)
{
	char *end = NULL;
	long v;

	p = skip_ws(p);
	if (!p || !*p)
		return -1;
	v = strtol(p, &end, 0);
	if (end == p)
		return -1;
	if (out)
		*out = (int)v;
	return 0;
}

static int parse_json_bool(const char *p, int *out)
{
	p = skip_ws(p);
	if (!p)
		return -1;
	if (!strncmp(p, "true", 4)) {
		if (out)
			*out = 1;
		return 0;
	}
	if (!strncmp(p, "false", 5)) {
		if (out)
			*out = 0;
		return 0;
	}
	return parse_json_int(p, out);
}

static int parse_json_string(const char *p, char *out, size_t out_len)
{
	size_t n = 0;

	p = skip_ws(p);
	if (!p || *p != '"')
		return -1;
	p++;
	while (*p && *p != '"') {
		if (n + 1 < out_len)
			out[n++] = *p;
		p++;
	}
	if (*p != '"')
		return -1;
	if (out_len)
		out[n] = '\0';
	return 0;
}

static int parse_levels_array(const char *p, struct pvla_stage *st)
{
	int i = 0;

	p = skip_ws(p);
	if (!p || *p != '[')
		return -1;
	p++;
	while (*p && *p != ']' && i < PVLA_WIRE_CHANNELS) {
		int v;

		p = skip_ws(p);
		if (*p == ',') {
			p++;
			continue;
		}
		if (*p == '"') {
			char tok[8];

			if (parse_json_string(p, tok, sizeof(tok)) != 0)
				return -1;
			if (pvla_stage_from_ch_spec(st, tok) == 0 && tok[1] == '\0') {
				/* single-char spec wrote channel 0; copy to i */
				st->levels[i] = st->levels[0];
				st->edges[i] = st->edges[0];
				if (i != 0) {
					st->levels[0] = PVLA_LEVEL_X;
					st->edges[0] = PVLA_EDGE_NONE;
				}
			} else if (tok[0] == 'x' || tok[0] == 'X') {
				st->levels[i] = PVLA_LEVEL_X;
			} else {
				return -1;
			}
			p = strchr(p + 1, '"');
			if (!p)
				return -1;
			p++;
		} else {
			if (parse_json_int(p, &v) != 0)
				return -1;
			if (v < 0 || v > 2)
				return -1;
			st->levels[i] = (uint8_t)v;
			while (*p && *p != ',' && *p != ']')
				p++;
		}
		i++;
	}
	return 0;
}

static int parse_edges_array(const char *p, struct pvla_stage *st)
{
	int i = 0;

	p = skip_ws(p);
	if (!p || *p != '[')
		return -1;
	p++;
	while (*p && *p != ']' && i < PVLA_WIRE_CHANNELS) {
		int v;

		p = skip_ws(p);
		if (*p == ',') {
			p++;
			continue;
		}
		if (*p == '"') {
			char tok[8];

			if (parse_json_string(p, tok, sizeof(tok)) != 0)
				return -1;
			if (tok[0] == 'r' || tok[0] == 'R')
				st->edges[i] = PVLA_EDGE_RISE;
			else if (tok[0] == 'f' || tok[0] == 'F')
				st->edges[i] = PVLA_EDGE_FALL;
			else if (tok[0] == 'e' || tok[0] == 'E' || tok[0] == 'b')
				st->edges[i] = PVLA_EDGE_BOTH;
			else
				st->edges[i] = PVLA_EDGE_NONE;
			p = strchr(p + 1, '"');
			if (!p)
				return -1;
			p++;
		} else {
			if (parse_json_int(p, &v) != 0)
				return -1;
			st->edges[i] = (uint8_t)(v & 3);
			while (*p && *p != ',' && *p != ']')
				p++;
		}
		i++;
	}
	return 0;
}

static const char *find_matching(const char *p, char open, char close)
{
	int depth = 0;
	int in_str = 0;
	int esc = 0;

	if (!p || *p != open)
		return NULL;
	for (; *p; p++) {
		if (in_str) {
			if (esc)
				esc = 0;
			else if (*p == '\\')
				esc = 1;
			else if (*p == '"')
				in_str = 0;
			continue;
		}
		if (*p == '"') {
			in_str = 1;
			continue;
		}
		if (*p == open)
			depth++;
		else if (*p == close) {
			depth--;
			if (depth == 0)
				return p;
		}
	}
	return NULL;
}

static const char *object_end(const char *p)
{
	return find_matching(p, '{', '}');
}

static const char *array_end(const char *p)
{
	return find_matching(p, '[', ']');
}

int pvla_cfg_from_recipe_json(const char *json, struct pvla_cfg *cfg, int *used)
{
	const char *p, *stages, *end, *obj, *obj_end;
	int pct, n = 0, enable = 0, immediate = 0;
	char proto[32];

	if (used)
		*used = 0;
	if (!json || !cfg)
		return -1;

	p = find_key(json, "trigger_line_pct");
	if (!p)
		p = find_key(json, "capture_ratio");
	if (p && parse_json_int(p, &pct) == 0)
		cfg->pct = clamp_pct(pct);

	p = find_key(json, "immediate");
	if (p && parse_json_bool(p, &immediate) == 0 && immediate) {
		cfg->immediate = 1;
		cfg->n_stages = 0;
		if (used)
			*used = 1;
		return 0;
	}

	p = find_key(json, "hw_enable");
	if (p)
		parse_json_bool(p, &enable);
	else
		enable = 1;

	p = find_key(json, "protocol");
	if (p && parse_json_string(p, proto, sizeof(proto)) == 0 &&
	    strcmp(proto, "pattern") != 0 && !enable) {
		cfg->immediate = 1;
		cfg->n_stages = 0;
		if (used)
			*used = 1;
		return 0;
	}
	if (p && parse_json_string(p, proto, sizeof(proto)) == 0 &&
	    strcmp(proto, "pattern") != 0) {
		/* Decoder recipes stay host-side unless hw_enable stages are set. */
	}

	stages = find_key(json, "hw_stages");
	if (stages && *stages == '[') {
		end = array_end(stages);
		obj = stages + 1;
		while (end && obj < end && n < PVLA_WIRE_MAX_STAGES) {
			const char *k;

			obj = skip_ws(obj);
			if (*obj == ',') {
				obj++;
				continue;
			}
			if (*obj != '{')
				break;
			obj_end = object_end(obj);
			if (!obj_end)
				break;
			pvla_stage_clear(&cfg->stages[n]);
			k = find_key(obj, "ch");
			if (k && k < obj_end) {
				char spec[64];

				if (*k == '"') {
					if (parse_json_string(k, spec, sizeof(spec)) == 0)
						pvla_stage_from_ch_spec(&cfg->stages[n], spec);
				} else if (*k == '[') {
					const char *q = k + 1;
					int ci = 0;

					while (*q && *q != ']' && ci < PVLA_WIRE_CHANNELS) {
						char tok[8];

						q = skip_ws(q);
						if (*q == ',') {
							q++;
							continue;
						}
						if (*q == '"') {
							if (parse_json_string(q, tok, sizeof(tok)) != 0)
								break;
							if (tok[0] == '0')
								cfg->stages[n].levels[ci] = PVLA_LEVEL_LOW;
							else if (tok[0] == '1')
								cfg->stages[n].levels[ci] = PVLA_LEVEL_HIGH;
							else if (tok[0] == 'r' || tok[0] == 'R')
								cfg->stages[n].edges[ci] = PVLA_EDGE_RISE;
							else if (tok[0] == 'f' || tok[0] == 'F')
								cfg->stages[n].edges[ci] = PVLA_EDGE_FALL;
							else if (tok[0] == 'e' || tok[0] == 'E')
								cfg->stages[n].edges[ci] = PVLA_EDGE_BOTH;
							q = strchr(q + 1, '"');
							if (!q)
								break;
							q++;
							ci++;
						} else {
							break;
						}
					}
				}
			}
			k = find_key(obj, "levels");
			if (k && k < obj_end)
				parse_levels_array(k, &cfg->stages[n]);
			k = find_key(obj, "edges");
			if (k && k < obj_end)
				parse_edges_array(k, &cfg->stages[n]);
			k = find_key(obj, "pulse_min");
			if (k && k < obj_end) {
				int v = 0;

				if (parse_json_int(k, &v) == 0)
					cfg->stages[n].pulse_min = (uint16_t)(v < 0 ? 0 : v);
			}
			k = find_key(obj, "pulse_max");
			if (k && k < obj_end) {
				int v = 0;

				if (parse_json_int(k, &v) == 0)
					cfg->stages[n].pulse_max = (uint16_t)(v < 0 ? 0 : v);
			}
			n++;
			obj = obj_end + 1;
		}
		if (n > 0 && enable) {
			cfg->n_stages = n;
			cfg->immediate = 0;
			if (used)
				*used = 1;
			return 0;
		}
	}

	p = find_key(json, "protocol");
	if (p && parse_json_string(p, proto, sizeof(proto)) == 0 &&
	    strcmp(proto, "pattern") != 0) {
		cfg->immediate = 1;
		cfg->n_stages = 0;
		if (used)
			*used = 1;
		return 0;
	}

	if (!enable) {
		p = find_key(json, "protocol");
		if (p && parse_json_string(p, proto, sizeof(proto)) == 0 &&
		    strcmp(proto, "pattern") == 0) {
			int value = 0x54;
			const char *pat = find_key(json, "pattern");

			if (pat) {
				if (*pat == '{') {
					const char *v = find_key(pat, "value");

					if (v)
						parse_json_int(v, &value);
				} else {
					parse_json_int(pat, &value);
				}
			}
			pvla_stage_from_pattern(&cfg->stages[0], (uint8_t)value, 8);
			cfg->n_stages = 1;
			cfg->immediate = 0;
			if (used)
				*used = 1;
			return 0;
		}
		/* Decoder recipes stay host-side: capture immediately. */
		if (p && parse_json_string(p, proto, sizeof(proto)) == 0 &&
		    strcmp(proto, "pattern") != 0) {
			cfg->immediate = 1;
			cfg->n_stages = 0;
			if (used)
				*used = 1;
			return 0;
		}
	}

	return 0;
}
