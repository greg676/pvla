# Hardware safety and bring-up

## Boards

PVLA bring-up uses an Alchitry Ft+ FT601 (`0403:601f`, 32-bit Sync 245) on top of one of:

| Board | FPGA | Ft+ pinout | `ft_data[0]` |
|---|---|---|---|
| Alchitry Au V2 | `xc7a35tftg256-1` | Au Ft+ V2 | `T8` |
| First-batch Alchitry Pt V2 | `xc7a100tfgg484-2` | `PT_ALPHA` | `AB13` |

- I/O standard: LVCMOS33
- Memory: BRAM + FT601 only. Do not attach a DDR3 capture path to this product.
- Production Pt V2 (`PT_V2`, `DATA[0]=R14`) is a different Ft+ map.

## Load rules

1. **SRAM only.** Program the FPGA configuration SRAM over JTAG.
2. **Never flash.** Do not use QSPI, `--write-flash`, `.mcs`, or `write_cfgmem`.
3. Power-cycle clears the image. That is required.
4. **Verilog review gate.** Do not SRAM-load a bitstream whose RTL has not been reviewed. PR #42 (fabric pattern lock + FT601 OUT) is in this tree and has **not** been SRAM-loaded.
5. After review, load with one of:

```bash
openFPGALoader --fpga-part xc7a35tftg256 --write-sram <file.bit>
# or
vivado -mode batch -source examples/alchitry-au-v2/tcl/program_ram.tcl -tclargs <file.bit>
```

`program_ram.tcl` refuses to run without a `.bit` path and only calls `program_hw_devices`.

First-batch Pt V2 (`PT_ALPHA`) catalog-IP example:

```bash
vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl
# after Verilog review, SRAM only:
examples/pt-alpha-catalog-ip/scripts/program_sram.sh \
  examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit
```

The Pt helpers refuse a non-`xc7a100t` JTAG device and never write flash.

## Bench capture bitstream

The live 8-ch stream used on the bench is the example capture top, not a drop-in BD wrapper:

```bash
cd examples/alchitry-au-v2
vivado -mode batch -source tcl/rebuild_la_capture.tcl
```

Then SRAM-load `bitstreams/la_capture_top_v2.bit` after review.

## Host capture

TX-forever images can stall a USB host. Prefer the hard-trigger path after review:

```bash
python3 host/ft601-capture/ft601_capture.py --arm --pattern-byte 0x54 --trig-pct 50 --sr capture.sr
```

Omit `--arm` only against an older TX-only SRAM image.

## What this VM cannot do

This extraction environment has no Vivado and no Au V2 / Ft+ hardware. Simulation and host self-tests can pass here. SRAM load, ILA-replacement bring-up, and PulseView USB capture remain bench work.
