# Alchitry Au V2 + Ft+ example

Bench bring-up for PVLA on `xc7a35tftg256-1` and FT601 `0403:601f`.

This example keeps the dedicated capture top that produced the live 8-ch @ 200 MS/s PulseView stream, updated with the PR #42 hard-trigger / OUT path.

**SRAM only. Never flash. Review the Verilog before the first load.** See [docs/HARDWARE_SAFETY.md](../../docs/HARDWARE_SAFETY.md).

```bash
# Capture bitstream
vivado -mode batch -source tcl/rebuild_la_capture.tcl

# Catalog IP Block Design
vivado -mode batch -source tcl/pvla_bd_example.tcl
```

Board files for the BD example live in `ip/boards`.
