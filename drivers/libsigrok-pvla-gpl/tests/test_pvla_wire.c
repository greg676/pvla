/*
 * CFG 0x03 / ARM / QUERY / ABORT framing, 4-word status, trigger index.
 * No USB hardware. GPL-3, lives only under drivers/libsigrok-pvla-gpl/.
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "../overlay/src/hardware/pvla/pvla_wire.h"

static int fail(const char *msg)
{
	fprintf(stderr, "FAIL: %s\n", msg);
	return 1;
}

static uint32_t u32le(const uint8_t *p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
	       ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

int main(void)
{
	uint8_t cmd[4];
	uint8_t blob[PVLA_WIRE_CFG_MAX_BYTES];
	struct pvla_cfg cfg;
	struct pvla_stage st;
	struct pvla_status status;
	uint32_t words[16];
	int n, i, pct, imm, nst;
	int ch[2] = {0, 2};
	int match_rise_fall[2] = {PVLA_SR_TRIGGER_RISING, PVLA_SR_TRIGGER_FALLING};
	uint32_t pre, post, dump, idx;

	pvla_pack_out_cmd(cmd, PVLA_CMD_ABORT, 0, 0);
	if (cmd[0] != 0x00 || cmd[1] != 0 || cmd[2] != 0 || cmd[3] != 0x50)
		return fail("ABORT framing");
	pvla_pack_out_cmd(cmd, PVLA_CMD_ARM, 0x54, 50);
	if (cmd[0] != 0x01 || cmd[1] != 0x54 || cmd[2] != 50 || cmd[3] != 0x50)
		return fail("ARM framing");
	pvla_pack_out_cmd(cmd, PVLA_CMD_QUERY, 0x54, 25);
	if (cmd[0] != 0x02 || cmd[1] != 0x54 || cmd[2] != 25 || cmd[3] != 0x50)
		return fail("QUERY framing");

	pvla_cfg_clear(&cfg);
	cfg.pct = 40;
	cfg.pretrig = 16384;
	cfg.posttrig = 2048;
	cfg.n_stages = 4;
	cfg.immediate = 0;

	pvla_stage_clear(&cfg.stages[0]);
	cfg.stages[0].levels[0] = PVLA_LEVEL_HIGH;
	cfg.stages[0].edges[0] = PVLA_EDGE_RISE;

	pvla_stage_clear(&cfg.stages[1]);
	cfg.stages[1].levels[1] = PVLA_LEVEL_HIGH;
	cfg.stages[1].pulse_min = 3;
	cfg.stages[1].pulse_max = 8;

	pvla_stage_clear(&cfg.stages[2]);
	cfg.stages[2].edges[2] = PVLA_EDGE_FALL;

	pvla_stage_clear(&cfg.stages[3]);
	cfg.stages[3].levels[3] = PVLA_LEVEL_LOW;
	cfg.stages[3].edges[3] = PVLA_EDGE_BOTH;
	cfg.stages[3].pulse_min = 2;

	n = pvla_pack_cfg(blob, sizeof(blob), &cfg);
	if (n != pvla_cfg_word_count(4, 0) * 4)
		return fail("CFG 4-stage length");
	for (i = 0; i < n / 4; i++)
		words[i] = u32le(blob + i * 4);
	if (pvla_unpack_cfg_header(words[0], &pct, &imm, &nst) != 0)
		return fail("CFG header unpack");
	if (nst != 4 || pct != 40 || imm)
		return fail("CFG header fields");
	if (words[1] != 16384 || words[2] != 2048)
		return fail("CFG depths");
	if ((words[3] & 0xffff) != 0x0001 || ((words[3] >> 16) & 0xffff) != 0x0001)
		return fail("stage0 levels");
	if ((words[4] & 0x3) != PVLA_EDGE_RISE)
		return fail("stage0 rising");
	if ((words[8] & 0xffff) != 3 || ((words[8] >> 16) & 0xffff) != 8)
		return fail("stage1 pulse");
	if (((words[10] >> 4) & 0x3) != PVLA_EDGE_FALL)
		return fail("stage2 falling");
	if (((words[13] >> 6) & 0x3) != PVLA_EDGE_BOTH)
		return fail("stage3 both edges");

	pvla_cfg_clear(&cfg);
	cfg.immediate = 1;
	cfg.n_stages = 0;
	cfg.pretrig = 16;
	cfg.posttrig = 8;
	n = pvla_pack_cfg(blob, sizeof(blob), &cfg);
	if (n != 12)
		return fail("immediate CFG length");
	if (pvla_unpack_cfg_header(u32le(blob), &pct, &imm, &nst) != 0 || !imm || nst != 0)
		return fail("immediate CFG header");

	/* sr_trigger: D0 rising, D2 falling. */
	if (pvla_stage_from_sr_matches(&st, ch, match_rise_fall, 2) != 0)
		return fail("sr match map");
	if (st.edges[0] != PVLA_EDGE_RISE || st.edges[2] != PVLA_EDGE_FALL)
		return fail("sr rising/falling");
	{
		int z = PVLA_SR_TRIGGER_ZERO, o = PVLA_SR_TRIGGER_ONE, e = PVLA_SR_TRIGGER_EDGE;
		int c0 = 0, c1 = 1, c2 = 2;

		pvla_stage_from_sr_matches(&st, &c0, &z, 1);
		if (st.levels[0] != PVLA_LEVEL_LOW)
			return fail("SR_TRIGGER_ZERO");
		pvla_stage_from_sr_matches(&st, &c1, &o, 1);
		if (st.levels[1] != PVLA_LEVEL_HIGH)
			return fail("SR_TRIGGER_ONE");
		pvla_stage_from_sr_matches(&st, &c2, &e, 1);
		if (st.edges[2] != PVLA_EDGE_BOTH)
			return fail("SR_TRIGGER_EDGE");
	}

	pvla_window_from_ratio(10000, 25, &pre, &post);
	if (pre != 2500)
		return fail("capture-ratio 25% pretrig");
	if (pre + 1 + post != 10000)
		return fail("capture-ratio window");
	dump = pvla_dump_bytes(16384, 2048);
	if (dump != 18436)
		return fail("dump bytes for CLI window");

	words[0] = 0x00545405u;
	words[1] = 7;
	words[2] = 3;
	words[3] = 80;
	if (pvla_unpack_status_words(words, 4, &status) != 0)
		return fail("status unpack");
	if (!status.locked || !status.dumped || status.overflow_cnt != 7 ||
	    status.drop_cnt != 3 || status.trigger_index != 80)
		return fail("4-word status fields");
	words[0] = 0xFFFF0000u;
	if (pvla_unpack_status_words(words, 1, &status) != 0 || status.locked ||
	    status.lock_index != -1)
		return fail("unlocked status");

	idx = pvla_clamp_trigger_index(80, 64, 64);
	if (idx != 63)
		return fail("clamp trigger past buffer");
	idx = pvla_clamp_trigger_index(20, 64, 16);
	if (idx != 20)
		return fail("in-range trigger index");
	idx = pvla_clamp_trigger_index(80, 64, 16);
	if (idx != 16)
		return fail("long-wait dump-relative trigger");
	idx = pvla_clamp_trigger_index(50000, 18432, 16384);
	if (idx != 16384)
		return fail("pretrig dump index");

	{
		const char *json =
			"{\"trigger_line_pct\":40,\"hw_enable\":true,\"hw_stages\":["
			"{\"ch\":[\"r\",\"x\",\"x\",\"x\",\"x\",\"x\",\"x\",\"x\"],\"pulse_min\":0,\"pulse_max\":0},"
			"{\"ch\":\"x1xxxxxx\",\"pulse_min\":3,\"pulse_max\":8}"
			"]}";
		int used = 0;

		pvla_cfg_clear(&cfg);
		if (pvla_cfg_from_recipe_json(json, &cfg, &used) != 0 || !used)
			return fail("recipe json");
		if (cfg.n_stages != 2 || cfg.pct != 40)
			return fail("recipe stages/pct");
		if (cfg.stages[0].edges[0] != PVLA_EDGE_RISE)
			return fail("recipe stage0 rise");
		if (cfg.stages[1].levels[1] != PVLA_LEVEL_HIGH ||
		    cfg.stages[1].pulse_min != 3 || cfg.stages[1].pulse_max != 8)
			return fail("recipe stage1 pulse");
	}

	/* Runtime width_mode / rate_div encoding & 4/8/16-bit unpacking */
	{
		int wm = -1, rd = -1;
		uint8_t raw4[4] = {0x10, 0x32, 0x54, 0x76};
		uint8_t raw8[4] = {0x11, 0x22, 0x33, 0x44};
		uint8_t raw16[4] = {0x34, 0x12, 0x78, 0x56};
		uint16_t u16[8];
		size_t got;

		pvla_mode_for_samplerate(400000000ULL, &wm, &rd);
		if (wm != PVLA_WIDTH_4 || rd != 0)
			return fail("400 MHz mode map");
		pvla_mode_for_samplerate(200000000ULL, &wm, &rd);
		if (wm != PVLA_WIDTH_8 || rd != 0)
			return fail("200 MHz mode map");
		pvla_mode_for_samplerate(100000000ULL, &wm, &rd);
		if (wm != PVLA_WIDTH_16 || rd != 0)
			return fail("100 MHz mode map");
		pvla_mode_for_samplerate(10000000ULL, &wm, &rd);
		if (wm != PVLA_WIDTH_16 || rd != 3)
			return fail("10 MHz mode map");

		pvla_cfg_clear(&cfg);
		cfg.immediate = 1;
		cfg.width_mode = PVLA_WIDTH_16;
		cfg.rate_div = 3;
		n = pvla_pack_cfg(blob, sizeof(blob), &cfg);
		if (n != 12)
			return fail("CFG immediate 16-bit length");
		if (pvla_unpack_cfg_mode(u32le(blob), &wm, &rd) != 0 || wm != PVLA_WIDTH_16 || rd != 3)
			return fail("CFG mode unpack");

		got = pvla_unpack_samples_u16(raw4, 4, PVLA_WIDTH_4, u16, 8);
		if (got != 8 || u16[0] != 0 || u16[1] != 1 || u16[6] != 6 || u16[7] != 7)
			return fail("4-bit unpack");
		got = pvla_unpack_samples_u16(raw8, 4, PVLA_WIDTH_8, u16, 8);
		if (got != 4 || u16[0] != 0x11 || u16[3] != 0x44)
			return fail("8-bit unpack");
		got = pvla_unpack_samples_u16(raw16, 4, PVLA_WIDTH_16, u16, 8);
		if (got != 2 || u16[0] != 0x1234 || u16[1] != 0x5678)
			return fail("16-bit unpack");

		if (pvla_dump_bytes_mode(256, 256, PVLA_WIDTH_4) != (32u + 1u + 32u) * 4u)
			return fail("4-bit dump bytes");
		if (pvla_dump_bytes_mode(64, 64, PVLA_WIDTH_16) != (32u + 1u + 32u) * 4u)
			return fail("16-bit dump bytes");
	}

	puts("PASS pvla wire CFG/ARM/QUERY/ABORT + status + trigger index");
	return 0;
}
