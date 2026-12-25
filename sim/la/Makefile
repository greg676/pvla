# Icarus self-check for the Au LA packer + 4 KiB FWFT + wrapping 00 01 02 03.
# No USB. -DICARUS selects the behavioral ping-pong (FIFO36 is synth-only).
IVERILOG ?= iverilog
VVP      ?= vvp
RTL      := ../../examples/alchitry-au-v2/rtl
IPHDL    := ../../ip/pvla/hdl
PAT_RTL  := $(RTL)/la/la_pattern.v
CMP_RTL  := $(RTL)/la/la_pattern_cmp.v
PP_RTL   := $(RTL)/la/la_pingpong_bram.v $(RTL)/la/la_fifo36_fwft.v
CAP_RTL  := $(RTL)/la/la_capture_core.v $(RTL)/ft601/ft601_sync_fifo.v $(CMP_RTL)
PVLA_SRC := $(IPHDL)/pvla_internal_src.v
PVLA_PK  := $(IPHDL)/pvla_word_packer.v
PVLA_TB  := ../tb_pvla_pack8_counter.v
PVLA_SAMP := ../../ip/pvla/hdl/pvla_samp_clk.v
PVLA_SAMP_TB := ../../ip/pvla/scripts/tb_pvla_samp_clk.v

.PHONY: all test clean

all: test

PVLA_CAP := $(IPHDL)/pvla_capture.v $(IPHDL)/pvla_word_packer.v $(IPHDL)/pvla_internal_src.v $(IPHDL)/pvla_seq_trigger.v $(IPHDL)/pvla_pretrig_bram.v $(IPHDL)/ft601_sync_fifo.v $(IPHDL)/la_pattern_cmp.v

test: tb_la_pattern.vvp tb_la_wrap_bytes.vvp tb_la_pingpong.vvp tb_la_pingpong_stream.vvp tb_la_pingpong_rate.vvp tb_la_capture_wr.vvp tb_la_capture_data.vvp tb_la_pattern_cmp.vvp tb_la_hard_trig.vvp tb_pvla_pack8_counter.vvp tb_pvla_samp_clk.vvp tb_pvla_seq_trigger.vvp tb_pvla_pretrig_bram.vvp tb_pvla_pack4_counter.vvp tb_pvla_capture_repeat.vvp tb_pvla_capture_window.vvp
	$(VVP) tb_la_pattern.vvp
	$(VVP) tb_la_wrap_bytes.vvp
	$(VVP) tb_la_pingpong.vvp
	$(VVP) tb_la_pingpong_stream.vvp
	$(VVP) tb_la_pingpong_rate.vvp
	$(VVP) tb_la_capture_wr.vvp
	$(VVP) tb_la_capture_data.vvp
	$(VVP) tb_la_pattern_cmp.vvp
	$(VVP) tb_la_hard_trig.vvp
	$(VVP) tb_pvla_pack8_counter.vvp
	$(VVP) tb_pvla_samp_clk.vvp
	$(VVP) tb_pvla_seq_trigger.vvp
	$(VVP) tb_pvla_pretrig_bram.vvp
	$(VVP) tb_pvla_pack4_counter.vvp
	$(VVP) tb_pvla_capture_repeat.vvp
	$(VVP) tb_pvla_capture_window.vvp

IVFLAGS  := -g2012 -DICARUS

tb_la_pattern.vvp: tb_la_pattern.v $(PAT_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_pattern.v $(PAT_RTL)

tb_la_wrap_bytes.vvp: tb_la_wrap_bytes.v $(PAT_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_wrap_bytes.v $(PAT_RTL)

tb_la_pingpong.vvp: tb_la_pingpong.v $(PP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_pingpong.v $(PP_RTL)

tb_la_pingpong_stream.vvp: tb_la_pingpong_stream.v $(PAT_RTL) $(PP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_pingpong_stream.v $(PAT_RTL) $(PP_RTL)

tb_la_pingpong_rate.vvp: tb_la_pingpong_rate.v $(PAT_RTL) $(PP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_pingpong_rate.v $(PAT_RTL) $(PP_RTL)

tb_la_capture_wr.vvp: tb_la_capture_wr.v $(PAT_RTL) $(PP_RTL) $(CAP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_capture_wr.v $(PAT_RTL) $(PP_RTL) $(CAP_RTL)

tb_la_capture_data.vvp: tb_la_capture_data.v $(PAT_RTL) $(PP_RTL) $(CAP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_capture_data.v $(PAT_RTL) $(PP_RTL) $(CAP_RTL)

tb_la_pattern_cmp.vvp: tb_la_pattern_cmp.v $(CMP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_pattern_cmp.v $(CMP_RTL)

tb_la_hard_trig.vvp: tb_la_hard_trig.v $(PAT_RTL) $(PP_RTL) $(CAP_RTL)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_la_hard_trig.v $(PAT_RTL) $(PP_RTL) $(CAP_RTL)

tb_pvla_pack8_counter.vvp: $(PVLA_TB) $(PVLA_SRC) $(PVLA_PK)
	$(IVERILOG) $(IVFLAGS) -o $@ $(PVLA_TB) $(PVLA_SRC) $(PVLA_PK)

tb_pvla_samp_clk.vvp: $(PVLA_SAMP_TB) $(PVLA_SAMP)
	$(IVERILOG) $(IVFLAGS) -o $@ $(PVLA_SAMP_TB) $(PVLA_SAMP)

tb_pvla_seq_trigger.vvp: tb_pvla_seq_trigger.v $(IPHDL)/pvla_seq_trigger.v
	$(IVERILOG) $(IVFLAGS) -o $@ tb_pvla_seq_trigger.v $(IPHDL)/pvla_seq_trigger.v

tb_pvla_pretrig_bram.vvp: tb_pvla_pretrig_bram.v $(IPHDL)/pvla_pretrig_bram.v
	$(IVERILOG) $(IVFLAGS) -o $@ tb_pvla_pretrig_bram.v $(IPHDL)/pvla_pretrig_bram.v

tb_pvla_pack4_counter.vvp: tb_pvla_pack4_counter.v $(PVLA_SRC) $(PVLA_PK)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_pvla_pack4_counter.v $(PVLA_SRC) $(PVLA_PK)

tb_pvla_capture_repeat.vvp: tb_pvla_capture_repeat.v $(PVLA_CAP)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_pvla_capture_repeat.v $(PVLA_CAP)

tb_pvla_capture_window.vvp: tb_pvla_capture_window.v $(PVLA_CAP)
	$(IVERILOG) $(IVFLAGS) -o $@ tb_pvla_capture_window.v $(PVLA_CAP)

clean:
	rm -f *.vvp
