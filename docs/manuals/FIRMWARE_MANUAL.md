# PVLA Firmware Manual (FPGA IP)

This manual describes the PVLA logic analyzer as an FPGA IP block: `greg676:user:pvla:1.0`. It explains the parameters, ports, clocking, runtime capture modes, capture pipeline, trigger engine, and the FT601 command protocol. It also shows how to add PVLA to a Vivado Block Design or an Alchitry Labs (Lucid) project, and how to build it.

The other two manuals are:

- [Hardware Manual](HARDWARE_MANUAL.md): boards, FT+ connection, reserved pins, LEDs, and SRAM loading.
- [Application Manual](APPLICATION_MANUAL.md): PulseView, `sigrok-cli-pvla`, and host tools.

## Contents

1. [What the IP does](#1-what-the-ip-does)
2. [Parameters and ports](#2-parameters-and-ports)
3. [Clocking](#3-clocking)
4. [Runtime capture modes](#4-runtime-capture-modes)
5. [Capture pipeline and pre-trigger BRAM](#5-capture-pipeline-and-pre-trigger-bram)
6. [Sequential trigger](#6-sequential-trigger)
7. [FT601 protocol](#7-ft601-protocol)
8. [Build flow](#8-build-flow)
9. [Integration](#9-integration)
10. [Timing and resources](#10-timing-and-resources)
11. [Related documents](#11-related-documents)

## 1. What the IP does

PVLA samples up to 16 internal FPGA signals on `probe_i[15:0]`, packs the samples into 32-bit words, stores them in a circular BRAM buffer, and sends a bounded capture window to the host through the FT601 on the FT+ board. The host arms the capture and sets the trigger over the same USB link.

PVLA uses FPGA fabric and BRAM only. It does not use DDR3/MIG, and it does not use the USB-JTAG link, so both stay free for your design.

![PVLA IP block diagram](../images/manuals/04-ip-block-diagram.png)

[Edit in Lucid](https://lucid.app/lucidchart/037169ed-15da-48fc-a4c7-713a95ca3347/edit) — page “4 IP block diagram”.

Sources: [`ip/pvla/hdl/`](../../ip/pvla/hdl/), [`ip/pvla/component.xml`](../../ip/pvla/component.xml).

## 2. Parameters and ports

### 2.1 Parameters

Defaults below are the user defaults in `component.xml`.

| Parameter | Default | Choices | Meaning |
|---|---|---|---|
| `C_NUM_CH` | 8 | 4, 8, 16 | **Default width** at power-on. The host can switch 4/8/16-bit at runtime. It does not change the `probe_i` width. |
| `C_SAMPLE_MHZ` | 200 | 400, 200, 100 | Advertised sample rate. Follows `C_NUM_CH` (400 / 200 / 100). |
| `C_SAMPLE_DIV` | 1 | 1, 2, 4, 8 | Extra sample divider used by the 8-bit path when `rate_div = 0`. Leave at 1 for normal use. |
| `C_SAMPLE_CLK_SRC` | 0 | 0 = MMCM from `ft_clk`, 1 = external `sample_clk` | Sample clock source. |
| `C_INPUT_PATH` | 1 | 0 = built-in test source, 1 = BD fabric probes | With 1, PVLA always captures `probe_i`. With 0, it captures the built-in counter or walking-one selected by `C_DEFAULT_SOURCE`. |
| `C_DEFAULT_SOURCE` | 0 | 0 = counter, 1 = walking-one, 2 = `probe_i` | Built-in test source. Only used when `C_INPUT_PATH = 0`. |
| `C_PRETRIG_BRAM` | 16 | 4–40 | Circular pre-trigger buffer size in RAMB36 blocks. 16 = 64 KiB = 16,384 × 32-bit words. |
| `C_PRETRIG_SAMPLES` | derived | — | `C_PRETRIG_BRAM * 1024 * (32 / C_NUM_CH)`. |
| `C_TRIG_STAGES` | 4 | 1–4 | Maximum sequential hardware trigger stages. |
| `C_DEFAULT_POST` | 2048 | — | Default post-trigger sample count. |
| `C_PAD_MODE` | 0 | 0 = IOBUF 245, 1 = ALWAYS_DRIVE | FT601 data pads. IOBUF is bidirectional and is needed for host commands. |
| `C_PHY` | 0 | 0 = FT601, 1 = STREAM | STREAM exposes an AXI-Stream master (`m_axis_*`) instead of the FT601 pads. |
| `C_BOARD` | 2 (`AU_V2`) | 0 = `PT_ALPHA`, 1 = `PT_V2`, 2 = `AU_V2` | FT+ pinout. **Set 0 for the first-batch Pt V2.** Board pin maps are applied in the top-level XDC (see [section 8](#8-build-flow)). |
| `C_HAS_AXI` | 0 | 0, 1 | Optional AXI4-Lite slave. Off by default. |
| `C_INCLUDE_BR_XDC` | 0 | 0, 1 | Optional Br Bank A probe pin XDC. Off by default; not needed for internal scoping. |
| `C_S_AXI_ADDR_WIDTH` | 8 | — | AXI4-Lite address width. |
| `C_S_AXI_DATA_WIDTH` | 32 | — | AXI4-Lite data width. |

Note: the Verilog default of `C_INPUT_PATH` in [`ip/pvla/hdl/pvla.v`](../../ip/pvla/hdl/pvla.v) is 0, but the packaged IP default in `component.xml` is 1. In a Vivado project you get the packaged default, 1 (BD fabric probes).

### 2.2 Ports

| Port | Direction | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Board clock, 100 MHz (`W19`). |
| `rst_n` | in | 1 | Board reset, active low (`N15`). |
| `sample_clk` | in | 1 | External sample clock, only when `C_SAMPLE_CLK_SRC = 1`. |
| `sample_rst_n` | in | 1 | External sample reset, active low. |
| `probe_i` | in | **16** | Internal signals to capture. Bit *n* is PulseView channel `Dn`. Always 16 bits wide. |
| `status_o` | out | 8 | Status bits, see below. |
| `mmcm_locked_o` | out | 1 | MMCM locked. |
| `ft_clk` | in | 1 | FT601 100 MHz clock (`H4`). |
| `ft_data` | inout | 32 | FT601 data bus. |
| `ft_be` | inout | 4 | FT601 byte enables. |
| `ft_rxf`, `ft_txe` | in | 1 each | FT601 FIFO flags. |
| `ft_oe`, `ft_rd`, `ft_wr` | out | 1 each | FT601 strobes. |
| `ft_reset`, `ft_wakeup` | out | 1 each | FT601 reset and wakeup. |
| `m_axis_*` | out/in | 32-bit data | AXI-Stream master, only with `C_PHY = 1`. |
| `s_axi_*` | slave | — | AXI4-Lite slave, only with `C_HAS_AXI = 1`. |

`status_o` bits (from `pvla.v`):

| Bit | Meaning |
|---|---|
| 0 | Armed |
| 1 | Triggered |
| 2 | Capture done |
| 3 | Overflow (sticky) |
| 4 | FIFO full |
| 5 | Source is `probe_i` |
| 6 | TX active |
| 7 | FIFO empty |

The example tops connect `status_o[0]` to `led[2]` (armed), `status_o[1]` to `led[3]` (triggered), and `mmcm_locked_o` to `led[1]`.

## 3. Clocking

- One MMCM (`pvla_clk_wiz`, an `MMCME2_ADV`) takes the 100 MHz `ft_clk` and produces `clk100`, `clk200`, and `clk400`. The VCO runs at 800 MHz.
- The capture core always runs on **`clk200`** (200 MHz), for every width. `pvla_samp_clk` ties `samp_clk` to `clk200`.
- **4-bit @ 400 MS/s** uses a small `clk400` → `clk200` 2:1 deserializer. It samples `probe_i[3:0]` on `clk400` and delivers two 4-bit samples per `clk200` cycle. The RTL comment gives its size as about 18 flip-flops.
- **16-bit @ 100 / 50 / 25 / 10 MS/s** uses a clock-enable divider on `clk200` (divide by 2, 4, 8, or 20).
- 8-bit modes also use the divider on `clk200`.
- The clock tree is MMCM → BUFG only. There is no BUFG → BUFGMUX cascade, which avoids the Artix-7 `Place 30-120` error.
- The FT601 interface runs on `ft_clk` (100 MHz). The board `clk` is used for FT601 reset timing.

![PVLA clock tree](../images/manuals/05-clock-tree.png)

[Edit in Lucid](https://lucid.app/lucidchart/037169ed-15da-48fc-a4c7-713a95ca3347/edit) — page “5 Clock tree”.

## 4. Runtime capture modes

The host selects the mode with the `CFG` command. No rebuild is needed. `probe_i[15:0]` is always 16 bits wide; the mode decides how many bits are kept.

| Mode | Width | Channels | Sample rate | Samples per 32-bit word | Max window (16 RAMB36) | `width_mode` | `rate_div` |
|---|---|---|---|---|---|---|---|
| 4-bit | 4 | `D0`–`D3` | 400 MS/s | 8 | 131,072 samples | 1 | 0 |
| 8-bit | 8 | `D0`–`D7` | 200 MS/s | 4 | 65,536 samples | 0 | 0 |
| 16-bit | 16 | `D0`–`D15` | 100 MS/s | 2 | 32,768 samples | 2 | 0 |
| 16-bit | 16 | `D0`–`D15` | 50 MS/s | 2 | 32,768 samples | 2 | 1 |
| 16-bit | 16 | `D0`–`D15` | 25 MS/s | 2 | 32,768 samples | 2 | 2 |
| 16-bit | 16 | `D0`–`D15` | 10 MS/s | 2 | 32,768 samples | 2 | 3 |

The RTL also accepts `rate_div` values in 8-bit mode (100 / 50 / 20 MS/s). The PulseView driver does not offer those rates; it maps every rate below 100 MHz to 16-bit mode.

At power-on, the width is set by `C_NUM_CH`: 4 → `width_mode = 1`, 8 → 0, 16 → 2.

Packing inside one 32-bit USB word (oldest sample first):

| Width | Layout |
|---|---|
| 4-bit | `[3:0]` = t+0 … `[31:28]` = t+7 |
| 8-bit | `[7:0]` = t+0 … `[31:24]` = t+3 |
| 16-bit | `[15:0]` = t+0, `[31:16]` = t+1 |

## 5. Capture pipeline and pre-trigger BRAM

1. **Source.** `probe_i` (or the built-in test source when `C_INPUT_PATH = 0`).
2. **Sample.** The divider, or the 4-bit deserializer, produces samples on `clk200`.
3. **Trigger.** The sequential trigger (`pvla_seq_trigger`) checks every sample.
4. **Pack.** Samples are packed into 32-bit words (`pvla_word_packer`).
5. **Store.** Words go into the circular pre-trigger BRAM (`pvla_pretrig_bram`). It keeps writing and overwriting until the trigger fires and the post-trigger count is reached.
6. **Freeze and dump.** The window (pre-trigger samples + trigger + post-trigger samples) is sent over the FT601 in 4 KiB bursts. Status is sent only in reply to `QUERY`.
7. **Pad.** Replies and dumps are padded to a multiple of 4 KiB, because the FT601 releases IN data only in full 4 KiB blocks. The host driver strips the padding.

Pre-trigger depth: with the default 16 RAMB36 the buffer holds 16,384 words. At 8-bit that is 65,536 samples; the pre-trigger depth actually kept is at most 65,532 samples (one word less).

![PVLA capture timeline](../images/manuals/06-capture-timeline.png)

[Edit in Lucid](https://lucid.app/lucidchart/037169ed-15da-48fc-a4c7-713a95ca3347/edit) — page “6 Capture timeline”.

## 6. Sequential trigger

- 1 to 4 stages (`C_TRIG_STAGES`, default 4). Stage *N+1* is checked only after stage *N* has matched.
- Each channel in a stage has one condition: don't care, low, high, rising, falling, or either edge. All conditioned channels in a stage must match on the same sample.
- Each stage can have a pulse-width range, `pulse_min` and `pulse_max`, in sample clocks (0–65535).
- **Immediate** trigger: fires on the first valid sample after ARM.
- Edge conditions need a previous sample, so they cannot match on the very first sample after ARM.

| `pulse_min` | `pulse_max` | Stage completes when |
|---|---|---|
| 0 | 0 | The condition is true on one sample. |
| > 0 | 0 | The condition has stayed true for at least `pulse_min` samples. |
| any | > 0 | The condition ends and its length was between `pulse_min` and `pulse_max`. |

If a qualified pulse is shorter than `pulse_min`, only that stage restarts. If it is longer than `pulse_max`, the whole sequence goes back to stage 0.

![PVLA sequential trigger flow](../images/manuals/07-sequential-trigger.png)

[Edit in Lucid](https://lucid.app/lucidchart/037169ed-15da-48fc-a4c7-713a95ca3347/edit) — page “7 Sequential trigger”.

How to set up triggers from the host is in the [Application Manual](APPLICATION_MANUAL.md#6-trigger-popup) and [docs/TRIGGERING.md](../TRIGGERING.md).

## 7. FT601 protocol

The host sends commands on the FT601 OUT endpoint. Every command word is little-endian, and the top byte `[31:24]` is the magic value **`0x50`**. The opcode is in `[7:0]`.

| Opcode | Name | Words | Purpose |
|---|---|---|---|
| `0x00` | ABORT | 1 | Stop the capture. |
| `0x01` | ARM | 1 | Arm. Without a preceding CFG, a legacy 8-bit level match from `[15:8]` is used. |
| `0x02` | QUERY | 1 | Ask for the 4-word status. |
| `0x03` | CFG | 3 + 3 per stage | Set trigger stages, pre/post depth, trigger-line percent, width, and rate. |

### 7.1 CFG format

| Word | Bits | Field |
|---|---|---|
| W0 | `[31:24]` | Magic `0x50` |
| W0 | `[23:21]` | Number of stages (0 means immediate) |
| W0 | `[20]` | Immediate |
| W0 | `[19:18]` | `rate_div` |
| W0 | `[17:16]` | `width_mode`: 0 = 8-bit, 1 = 4-bit, 2 = 16-bit |
| W0 | `[15:8]` | Trigger-line percent (0–100) |
| W0 | `[7:0]` | Opcode `0x03` |
| W1 | `[31:0]` | Pre-trigger samples |
| W2 | `[31:0]` | Post-trigger samples |
| per stage | word 0 | `[15:0]` level value, `[31:16]` level care mask |
| per stage | word 1 | Edge kind, 2 bits per channel: 00 none, 01 rising, 10 falling, 11 both |
| per stage | word 2 | `[15:0]` `pulse_min`, `[31:16]` `pulse_max` |

The MIT Python helper [`host/ft601-capture/pvla_protocol.py`](../../host/ft601-capture/pvla_protocol.py) documents the same layout, but it does not set `width_mode` or `rate_div`, so its CFG words leave both at 0 (8-bit, `rate_div = 0`). The PulseView / libsigrok driver sets both.

### 7.2 Status

Status IN is four 32-bit words, sent only after `QUERY`:

| Word | Content |
|---|---|
| 0 | Flags and lock index. Bit 0 locked, bit 1 overflow, bit 2 dumped, bit 3 pending arm, bits `[5:4]` `width_mode`, bits `[7:6]` `rate_div`, `[15:8]` pattern, `[31:16]` lock index (`0xFFFF` if not locked). |
| 1 | Overflow count |
| 2 | Drop count |
| 3 | Trigger sample index (buffer-relative) |

Status replies and sample dumps are padded to a multiple of **4 KiB**.

A typical capture from the driver: `ABORT` + `QUERY` to clear leftovers, `CFG` + `QUERY`, `ARM`, read the dump, `QUERY` for the trigger index. Stop sends `ABORT` + `QUERY`.

## 8. Build flow

The catalog IP is in [`ip/`](../../ip/). Checks that do not need Vivado:

```bash
python3 ip/pvla/scripts/check_pvla_ip.py
python3 ip/pvla/scripts/tb_pvla_word_packer.py
make -C sim/la test
```

Vivado batch builds on gj-007 go through the build scheduler, not a direct `vivado` call:

```bash
~/bin/vivado-submit --job pvla-pt-alpha --host auto --prefer r7 --bot pvla -- \
  vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl
~/bin/vivado-status --remote
```

Build notes:

- Use **global synthesis** so the 36 FT601 `IOBUF`s (32 data + 4 byte enable) stay bidirectional. For a Block Design: `set_property synth_checkpoint_mode None [get_files your_bd.bd]`. For an IP: `set_property generate_synth_checkpoint false [get_files pvla_0.xci]`.
- The catalog IP packages only the FT601 timing and implementation XDCs. Board `PACKAGE_PIN` maps are applied at the top level, for example [`examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc`](../../examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc).
- The example build fails if the implemented netlist does not contain exactly 36 `IOBUF` cells.
- Load the result to SRAM only. See the [Hardware Manual](HARDWARE_MANUAL.md#9-loading-a-bitstream-sram-only).

## 9. Integration

### 9.1 Vivado Block Design

1. In Vivado, open **Settings → IP → Repository**, add `<repo>/ip` (the folder that contains `pvla/component.xml`), and refresh the catalog.
2. Create a Block Design and add **PVLA** (`greg676:user:pvla:1.0`).
3. Set `C_BOARD = 0` for the first-batch Pt V2, keep `C_INPUT_PATH = 1`, and set `C_NUM_CH` to the power-on default width you want.
4. Connect `clk`, `rst_n`, and the single collapsible `FT601` bus interface (`greg676:interface:ft601:1.0`) to top-level ports. The IP's BD automation connects clock/reset and promotes `pvla_0/FT601` to one external `/FT601` interface port (wrapper ports `FT601_*`). Existing BD users upgrading from core revision <= 18 should run `update_ip_catalog -rebuild`, run `upgrade_ip`, remove the old loose `ft_*` ports, reconnect `pvla_0/FT601` to external `/FT601`, and update XDC port names to `FT601_*`.
5. Connect up to 16 internal signals of your design to `probe_i[15:0]`.
6. Drive the LEDs from `status_o` and `mmcm_locked_o`, including a blink ID on `led[0]`.
7. Add the board XDC, set global synthesis, and build.

The worked example is [`examples/pt-alpha-bd-counter-demo/`](../../examples/pt-alpha-bd-counter-demo/): a 16-bit counter clocked by the 100 MHz board `clk` feeds `probe_i[15:0]`, and `pvla_led_id2` drives the LEDs.

| Demo setting | Value |
|---|---|
| `C_INPUT_PATH` | 1 |
| `C_NUM_CH` | 16 |
| `C_BOARD` | 0 (`PT_ALPHA`) |
| `C_PRETRIG_BRAM` | 16 |
| `C_TRIG_STAGES` | 4 |

![PVLA Block Design counter demo](../images/manuals/08-block-design.png)

[Edit in Lucid](https://lucid.app/lucidchart/037169ed-15da-48fc-a4c7-713a95ca3347/edit) — page “8 Block Design view”.

The screenshots in [`docs/media/pvla-bd-tutorial/`](../../docs/media/pvla-bd-tutorial/) show the IP catalog and customization dialog.

### 9.2 Alchitry Labs / Lucid

An Alchitry Labs project written in Lucid is in [`examples/alchitry-labs-lucid/`](../../examples/alchitry-labs-lucid/), with a walkthrough in [`examples/alchitry-labs-lucid/TUTORIAL.md`](../../examples/alchitry-labs-lucid/TUTORIAL.md). It instantiates the PVLA Verilog sources from a Lucid top module (`alchitry_top.luc`) and feeds `probe_i` with a demo counter, a small state machine, a strobe, and a slow square wave.

1. Open `examples/alchitry-labs-lucid/pvla_lucid_demo.alp` (Alchitry Pt V2 100T) or `examples/alchitry-labs-lucid/pvla_lucid_demo_au_v2.alp` (Alchitry Au V2) in Alchitry Labs 2.
2. Check the FT+ constraint for your board. The project defaults to the Labs file `Constraints/ft_plus_v2.acf` (`PINOUT(V2)`, `ft_data[0] = R14`), which is the **production** Pt V2 map. For the tested first-batch board, replace that constraint with `constraint/ft_plus_v2_pt_alpha.acf` (`PINOUT(PT_ALPHA)`, `ft_data[0] = AB13`) and set `#C_BOARD(0)` in `source/alchitry_top.luc`. The checked-in Lucid top sets `#C_BOARD(1)`.
3. Wire your internal signals to `probe_i` in `alchitry_top.luc`, and keep an LED blink ID.
4. Build. Plain Alchitry Labs builds close timing with 36/36 FT601 IOBUFs and zero `Place 30-120`: WNS +0.140 ns / WHS +0.060 ns on production Pt V2, WNS +0.028 ns / WHS +0.089 ns on `PT_ALPHA`, and WNS +0.322 ns / WHS +0.055 ns on **Alchitry Au V2** (`xc7a35tftg256-2`). `tcl/build_vivado.tcl` is an optional extra pass.
5. Load the `.bit` to SRAM only. See the [Hardware Manual](HARDWARE_MANUAL.md#9-loading-a-bitstream-sram-only).

## 10. Timing and resources

The root README reports, for Vivado 2025.2 on `xc7a100tfgg484-2`: about 1,402 LUTs, about 1,709 flip-flops, 16 RAMB36, 1 MMCM, 36/36 FT601 `IOBUF`s, WNS +0.066 ns (runtime build) and +0.178 ns (BD demo), WHS +0.059 to +0.070 ns, and no `Place 30-120`.

For comparison, the routed reports of the BD counter demo project on gj-007 (December 26, 2026) show WNS +0.086 ns, WHS +0.063 ns, 1,333 LUTs, 1,676 registers, 16 RAMB36, and 1 MMCM. Numbers vary slightly between builds.

**Alchitry Au V2 (`xc7a35tftg256-1`, Vivado 2025.2 catalog IP, `examples/alchitry-au-v2/tcl/build_au_v2_catalog.tcl`):**
- **Timing:** WNS `+0.003 ns`, WHS `+0.052 ns`, WPWS `+0.345 ns` — 0 failing endpoints across all clock domains including 400 MHz (`c2` `+0.266 ns`, `c2 -> c1` `+0.098 ns`), 200 MHz (`c1` `+0.003 ns`), and 100 MHz FT601 (`ft_clk` `+0.094 ns`).
- **IOBUFs & Placement:** `36 / 36` FT601 `IOBUF`s, 0 `Place 30-120`.
- **Utilization:** `1,372 / 20,800` LUTs (6.60%), `1,740 / 41,600` FFs (4.18%), `16 / 50` RAMB36 (32.00%), `1 / 5` MMCM.

## 11. Related documents

- [Hardware Manual](HARDWARE_MANUAL.md)
- [Application Manual](APPLICATION_MANUAL.md)
- [docs/ARCHITECTURE.md](../ARCHITECTURE.md)
- [docs/VIVADO_GUIDE.md](../VIVADO_GUIDE.md) — step-by-step Vivado 2025.2 IP user guide
- [docs/VIVADO_IP_WIZARD.md](../VIVADO_IP_WIZARD.md)
- [docs/TRIGGERING.md](../TRIGGERING.md)
- [ip/pvla/README.md](../../ip/pvla/README.md)
