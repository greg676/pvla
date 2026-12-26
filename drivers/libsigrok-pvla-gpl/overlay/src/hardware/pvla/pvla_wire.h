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

#ifndef PVLA_WIRE_H
#define PVLA_WIRE_H

#include <stddef.h>
#include <stdint.h>

#define PVLA_CMD_MAGIC		0x50
#define PVLA_CMD_ABORT		0x00
#define PVLA_CMD_ARM		0x01
#define PVLA_CMD_QUERY		0x02
#define PVLA_CMD_CFG		0x03

#define PVLA_EDGE_NONE		0
#define PVLA_EDGE_RISE		1
#define PVLA_EDGE_FALL		2
#define PVLA_EDGE_BOTH		3

#define PVLA_LEVEL_LOW		0
#define PVLA_LEVEL_HIGH		1
#define PVLA_LEVEL_X		2

#define PVLA_WIRE_CHANNELS	16
#define PVLA_WIRE_MAX_STAGES	4
#define PVLA_WIRE_SPW		4	/* 8-ch packing: 4 samples / USB word */
#define PVLA_WIDTH_8		0	/* 8-bit @ 200 MS/s (4 samples/word) */
#define PVLA_WIDTH_4		1	/* 4-bit @ 400 MS/s (8 samples/word) */
#define PVLA_WIDTH_16		2	/* 16-bit @ 100/50/25/10 MS/s (2 samples/word) */
#define PVLA_BRAM_WORDS		16384u
#define PVLA_WIRE_STATUS_WORDS	4
#define PVLA_WIRE_STATUS_BYTES	16
#define PVLA_WIRE_CFG_MAX_BYTES	(4 * (3 + 3 * PVLA_WIRE_MAX_STAGES))

#define PVLA_DEFAULT_WINDOW	65536u
#define PVLA_BRAM_SAMPLES	65536u

/* libsigrok 0.5.2 enum sr_trigger_matches (kept numeric so tests need no libsigrok). */
#define PVLA_SR_TRIGGER_ZERO	1
#define PVLA_SR_TRIGGER_ONE	2
#define PVLA_SR_TRIGGER_RISING	3
#define PVLA_SR_TRIGGER_FALLING	4
#define PVLA_SR_TRIGGER_EDGE	5

struct pvla_stage {
	uint8_t levels[PVLA_WIRE_CHANNELS];
	uint8_t edges[PVLA_WIRE_CHANNELS];
	uint16_t pulse_min;
	uint16_t pulse_max;
};

struct pvla_cfg {
	int n_stages;
	int immediate;
	int pct;
	int width_mode;
	int rate_div;
	uint32_t pretrig;
	uint32_t posttrig;
	struct pvla_stage stages[PVLA_WIRE_MAX_STAGES];
};

struct pvla_status {
	int locked;
	int overflow;
	int dumped;
	int will_arm;
	uint8_t pattern;
	int lock_index;		/* -1 if unlocked (0xFFFF) */
	uint32_t overflow_cnt;
	uint32_t drop_cnt;
	uint32_t trigger_index;
};

void pvla_stage_clear(struct pvla_stage *st);
void pvla_cfg_clear(struct pvla_cfg *cfg);

void pvla_pack_out_cmd(uint8_t out[4], int opcode, int pattern, int pct);
int pvla_cfg_word_count(int n_stages, int immediate);
int pvla_pack_cfg(uint8_t *out, size_t out_len, const struct pvla_cfg *cfg);
int pvla_unpack_cfg_header(uint32_t word, int *pct, int *immediate, int *n_stages);
int pvla_unpack_cfg_mode(uint32_t word, int *width_mode, int *rate_div);
uint32_t pvla_spw_for_width(int width_mode);
uint32_t pvla_max_samples_for_width(int width_mode);
void pvla_mode_for_samplerate(uint64_t samplerate_hz, int *width_mode, int *rate_div);
void pvla_window_from_ratio_mode(uint64_t limit_samples, int pct, int width_mode,
				 uint32_t *pretrig, uint32_t *posttrig);
uint32_t pvla_dump_bytes_mode(uint32_t pretrig, uint32_t posttrig, int width_mode);
size_t pvla_unpack_samples_u16(const uint8_t *raw, size_t raw_bytes, int width_mode,
			       uint16_t *out, size_t max_samples);

uint32_t pvla_encode_level_word(const uint8_t *levels, int n);
uint32_t pvla_encode_edge_word(const uint8_t *edges, int n);

int pvla_unpack_status_words(const uint32_t *words, int nwords, struct pvla_status *st);
int pvla_unpack_status_bytes(const uint8_t *buf, size_t len, struct pvla_status *st);

void pvla_window_from_ratio(uint64_t limit_samples, int pct,
			    uint32_t *pretrig, uint32_t *posttrig);
uint32_t pvla_dump_bytes(uint32_t pretrig, uint32_t posttrig);
uint32_t pvla_clamp_trigger_index(uint32_t hw_index, uint32_t n_samples,
				  uint32_t pretrig);

int pvla_map_sr_match(int match, uint8_t *level, uint8_t *edge);
int pvla_stage_from_sr_matches(struct pvla_stage *st,
			       const int *channel_index, const int *match, int n);
int pvla_stage_from_pattern(struct pvla_stage *st, uint8_t pattern, int width);
int pvla_stage_from_ch_spec(struct pvla_stage *st, const char *spec);

int pvla_cfg_from_recipe_json(const char *json, struct pvla_cfg *cfg, int *used);

#endif
