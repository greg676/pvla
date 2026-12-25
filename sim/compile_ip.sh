#!/bin/sh
# Elaborate the catalog IP with Icarus + UNISIM stubs. Not a timing sim.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
iverilog -g2012 -DICARUS -o /tmp/pvla_ip.vvp \
  "$ROOT/sim/xilinx_stubs.v" \
  "$ROOT/ip/pvla/hdl/ft601_sync_fifo.v" \
  "$ROOT/ip/pvla/hdl/ft601_reset.v" \
  "$ROOT/ip/pvla/hdl/la_fifo36_fwft.v" \
  "$ROOT/ip/pvla/hdl/la_pattern_cmp.v" \
  "$ROOT/ip/pvla/hdl/pvla_seq_trigger.v" \
  "$ROOT/ip/pvla/hdl/pvla_pretrig_bram.v" \
  "$ROOT/ip/pvla/hdl/pvla_word_packer.v" \
  "$ROOT/ip/pvla/hdl/pvla_clk_wiz.v" \
  "$ROOT/ip/pvla/hdl/pvla_samp_clk.v" \
  "$ROOT/ip/pvla/hdl/pvla_internal_src.v" \
  "$ROOT/ip/pvla/hdl/pvla_axi_lite.v" \
  "$ROOT/ip/pvla/hdl/pvla_capture.v" \
  "$ROOT/ip/pvla/hdl/pvla.v"
echo "PASS iverilog elaborate pvla (UNISIM stubs)"
