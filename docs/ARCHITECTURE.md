# Architecture

PVLA is a single Vivado IP block that samples internal FPGA signals (or optional external pins), packs them into 32-bit FT601 USB words, and streams a bounded capture to the host.

## Resource rule

The core uses fabric, BRAM, and the Ft+ FT601 pins. It does not take the host design's DDR controller and does not use the USB-JTAG debug link that a Xilinx ILA occupies.

## Data path

```
probe_i[C_NUM_CH-1:0]
        │
        ▼
 internal source mux  (counter / walking-one / probe_i)
        │
        ▼
 word packer  4-bit×8 | 8-bit×4 | 16-bit×2  →  32-bit USB word
        │
        ▼
 FIFO36 FWFT banks (4 KiB occupancy dump)
        │
        ▼
 FT601 245 PHY  (Lucid DATA-before-WR, 4 KiB bursts)
        │
        ▼
 host IN  →  CLI / PulseView .sr / sigrok decoders
```

`C_NUM_CH` selects packing:

| Width | Samples per USB word | Sample clock |
|---|---|---|
| 4 | 8 | 400 MHz |
| 8 | 4 | 200 MHz |
| 16 | 2 | 100 MHz |

All three packers are instantiated; the width mux selects one. Sample clocks come from an MMCM wrapper (`pvla_clk_wiz`) fed by `ft_clk`. The wizard `C_NUM_CH` picks the already-buffered 400/200/100 MHz MMCM output (`pvla_samp_clk`). That keeps the Artix-7 clock tree at MMCM → BUFG and avoids the `BUFG → BUFGMUX → BUFGMUX` cascade that fails Place 30-120. FT601 DATA stays at 100 MHz.

## Trigger and stop

Fabric runs a 1–4 stage sequential hardware trigger (`pvla_seq_trigger`): per-stage levels (high/low/don't-care), edges (rising/falling/both), and pulse-width min/max in sample clocks. Immediate and single-stage ARM stay available. Protocol-decoder triggers (I2C/SPI/UART/Parallel) stay on the host.

Packed samples land in a circular pre-trigger BRAM (`pvla_pretrig_bram`, `C_PRETRIG_BRAM` 4–40 RAMB36, default 16 → 64 KiB). After the trigger plus the post-trigger count, capture freezes and dumps that window over FT601 in 4 KiB PHY bursts, then returns status. Dump start waits on freeze, not independent-bank flags.

Host OUT (magic `0x50`):

| Opcode | Words | Role |
|---|---|---|
| `0x00` ABORT | 1 | Stop, status IN |
| `0x01` ARM | 1 | Arm; legacy 8-bit level if no CFG |
| `0x02` QUERY | 1 | Status IN |
| `0x03` CFG | 3 + 3×stages | Stages, pre/post depth, trigger-line percent |

Status IN is four words: compat flags + lock index, overflow count, drop count, trigger sample index.

## Two RTL tops

| Top | Role |
|---|---|
| `ip/pvla/hdl/pvla.v` | Catalog IP / wizard product |
| `examples/alchitry-au-v2/rtl/la/la_capture_top.v` | Bench capture bitstream used for SRAM bring-up |
| `examples/pt-alpha-catalog-ip/rtl/pvla_pt_alpha_top.v` | PT_ALPHA wrapper around catalog IP `greg676:user:pvla:1.0` |

The live PulseView stream on the bench came from the example capture top. The catalog IP is the product drop-in; BD GUI → USB samples still needs a Vivado + hardware smoke test.

## Host

- `host/` (MIT): USB transport, capture CLI, `.sr` export, trigger recipe applet.
- `drivers/libsigrok-pvla-gpl/` (GPL-3): libsigrok `pvla` driver and PulseView overlay.
