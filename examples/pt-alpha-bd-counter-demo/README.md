# PVLA Counter Demo (Vivado 2025.2 Block Design)

Self-contained Vivado 2025.2 IP Integrator Block Design example for the first-batch **Alchitry Pt V2 (`PT_ALPHA`, `xc7a100tfgg484-2`) + FT+ (FT601 on Bank A)**.

## What's on the Block Design (`pvla_bd.bd`)

- **`demo_signal_counter_0`** (`rtl/demo_signal_counter.v`) — standalone internal FPGA 16-bit counter clocked by the 100 MHz board `clk`
- **`pvla_0`** (`greg676:user:pvla:1.0`) — PVLA catalog IP configured with `C_INPUT_PATH = 1` (BD Fabric Probes) and `C_NUM_CH = 16`, exposing all FT601 pins as one collapsible **`FT601`** bus interface (`greg676:interface:ft601:1.0`) wired to the external `/FT601` interface port
- **`pvla_led_id2_0`** (`rtl/pvla_led_id2.v`) — optional status LEDs (`led[0]` ID 2 blink, MMCM lock, armed, triggered, version)

Swap `demo_signal_counter_0` for your own internal FPGA logic and wire your signals into `pvla_0/probe_i[15:0]`.

## Build

From the repository root:

```bash
vivado -mode batch -source examples/pt-alpha-bd-counter-demo/tcl/build_demo.tcl
```

The script uses the repository's `ip/` catalog via relative path, builds with **Global** synthesis (`synth_checkpoint_mode None`) so all 36 FT601 `IOBUF`s remain bidirectional, and writes `examples/pt-alpha-bd-counter-demo/bitstreams/pvla_counter_demo.bit`.

## Load (SRAM only — never flash)

```bash
openFPGALoader --fpga-part xc7a100tfgg484 --write-sram examples/pt-alpha-bd-counter-demo/bitstreams/pvla_counter_demo.bit
```

See [`docs/PINOUT.md`](../../docs/PINOUT.md) for the reserved FT+ pin map (Bank A and Bank B `B3`–`B24`) and the root [`README.md`](../../README.md) for PulseView installation and capture steps.

