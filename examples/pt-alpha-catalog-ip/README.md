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
| 0 | `P19` | **~2 Hz heartbeat** (toggle every 250 ms). Distinct from an ~11.9 Hz blink. |
| 1 | `P20` | MMCM lock |
| 2 | `T21` | Armed |
| 3 | `R19` | Triggered |
| 4 | `V22` | Overflow |
| 5 | `U21` | Capture done |
| 6 | `T20` | TX active |
| 7 | `W20` | FT601 clock heartbeat |

## Build (gj-007, Vivado 2025.2)

From the repository root:

```bash
vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl
```

The bitstream lands in `examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit`.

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
