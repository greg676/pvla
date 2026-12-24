# Alchitry Pt V2 first-batch (`PT_ALPHA`) + Ft+ example

Bench bring-up for PVLA on first-batch Alchitry Pt V2 (`xc7a100tfgg484-2`) and FT601 `0403:601f`.

Ft+ pinout is **PT_ALPHA**: `ft_data[0]` = **AB13**. Production Pt V2 (`DATA[0]` = R14) is a different map.

This example instantiates the catalog IP hard-trigger capture (`pvla_capture`, `pvla_clk_wiz`, FT601 PHY) at 8 ch / 200 MS/s. The sample clock is the MMCM 200 MHz output. Buffering is BRAM + FT601 only. No DDR3 / MIG.

**SRAM only. Never flash. Review the Verilog before the first load.** See [docs/HARDWARE_SAFETY.md](../../docs/HARDWARE_SAFETY.md).

```bash
# Capture bitstream
vivado -mode batch -source tcl/rebuild_la_capture.tcl
```

The bitstream lands in `bitstreams/la_capture_top_pt_alpha.bit`. Do not SRAM-load until the RTL review is done.
