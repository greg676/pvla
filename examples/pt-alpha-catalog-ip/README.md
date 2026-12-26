# PT_ALPHA catalog-IP example

Self-contained Vivado 2025.2 batch build for first-batch Alchitry Pt V2 (`xc7a100tfgg484-2`) + Ft+ (`PT_ALPHA`, `ft_data[0]=AB13`).

This example instantiates the catalog IP `greg676:user:pvla:1.0` with:

| Parameter | Value |
|---|---|
| `C_BOARD` | `0` (`PT_ALPHA`) |
| `C_NUM_CH` | `8` |
| `C_SAMPLE_MHZ` | `200` |
| `C_PRETRIG_BRAM` | `16` |
| `C_TRIG_STAGES` | `4` |

Buffering is BRAM + FT601 only. No DDR3 / MIG.

## LEDs

| LED | Pin | Meaning |
|---|---|---|
| 0 | `P19` | **ID 2 blink pattern**: 2 quick blinks (100 ms on / 100 ms off), then 0.5 s off, repeating |
| 1 | `P20` | MMCM lock |
| 2 | `T21` | Armed |
| 3 | `R19` | Triggered |
| 4..7 | `V22, U21, T20, W20` | Build version `1` (`led[4]` = LSB) |

## Build (gj-007, Vivado 2025.2)

From the repository root:

```bash
vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl
```

The bitstream lands in `examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit`.

The build uses global synthesis (`generate_synth_checkpoint false`) so the 36 FT601 `IOBUF` pads are kept, and it fails if the implemented netlist does not contain exactly 36 `IOBUF` cells. FT601 `set_input_delay` / `set_output_delay` live in `constraints/pt_alpha_board.xdc`.

## SRAM load (after Verilog review)

**SRAM / JTAG only. Never QSPI, never flash.** These helpers refuse a non-`xc7a100t` device and refuse `.mcs` / `--write-flash`.

```bash
examples/pt-alpha-catalog-ip/scripts/program_sram.sh \
  examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit
# or
vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/program_ram.tcl -tclargs \
  examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit
```

Do not run those helpers until the RTL review is done. This tree does not program the board.
