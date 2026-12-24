# Hardware safety and bring-up

## Boards

PVLA bring-up uses an Alchitry Ft+ FT601 (`0403:601f`, 32-bit Sync 245) on top of one of:

| Board | FPGA | Ft+ pinout | `ft_data[0]` |
|---|---|---|---|
| Alchitry Au V2 | `xc7a35tftg256-1` | Au Ft+ V2 | `T8` |
| First-batch Alchitry Pt V2 | `xc7a100tfgg484-2` | `PT_ALPHA` | `AB13` |

- I/O standard: LVCMOS33
- Memory: BRAM + FT601 only. Do not attach a DDR3 capture path to this product.
- Production Pt V2 (`PT_V2`, `DATA[0]=R14`) is a different Ft+ map. The current bench board is first-batch `PT_ALPHA`.

## Load rules

1. **SRAM only.** Program the FPGA configuration SRAM over JTAG.
2. **Never flash.** Do not use QSPI, `--write-flash`, `.mcs`, or `write_cfgmem`.
3. Power-cycle clears the image. That is required.
4. **Verilog review gate.** Do not SRAM-load a bitstream whose RTL has not been reviewed. The hard-trigger capture path in this tree has **not** been SRAM-loaded.
5. After review, load with the matching part:

Au V2:

```bash
openFPGALoader --fpga-part xc7a35tftg256 --write-sram <file.bit>
# or
vivado -mode batch -source examples/alchitry-au-v2/tcl/program_ram.tcl -tclargs <file.bit>
```

First-batch Pt V2 (`PT_ALPHA`):

```bash
openFPGALoader --fpga-part xc7a100tfgg484 --write-sram <file.bit>
# or
vivado -mode batch -source examples/alchitry-platinum-v2/tcl/program_ram.tcl -tclargs <file.bit>
```

Each `program_ram.tcl` refuses to run without a `.bit` path and only calls `program_hw_devices`. The Pt script also refuses a non-`xc7a100t` JTAG device.

## Bench capture bitstream

Au V2 live 8-ch stream used the dedicated example capture top:

```bash
cd examples/alchitry-au-v2
vivado -mode batch -source tcl/rebuild_la_capture.tcl
```

First-batch Pt V2 uses the catalog IP hard-trigger capture through a board wrapper:

```bash
cd examples/alchitry-platinum-v2
vivado -mode batch -source tcl/rebuild_la_capture.tcl
```

Then SRAM-load the matching `.bit` after review. Do not load an Au `xc7a35t` bitstream onto Pt, or a production `PT_V2` pin map onto first-batch `PT_ALPHA`.

## Host capture

TX-forever images can stall a USB host. Prefer the hard-trigger path after review:

```bash
python3 host/ft601-capture/ft601_capture.py --arm --pattern-byte 0x54 --trig-pct 50 --sr capture.sr
```

Omit `--arm` only against an older TX-only SRAM image.

## What this VM cannot do

This extraction environment has no Vivado and no Au V2 / Pt V2 / Ft+ hardware. Simulation and host self-tests can pass here. SRAM load, ILA-replacement bring-up, and PulseView USB capture remain bench work.
