# PVLA hardware triggers

How to arm, trigger, and capture with the PVLA FPGA trigger engine from
PulseView, `sigrok-cli-pvla`, and the standalone Python host tool.
Everything below was checked against the code at `main` (`425f7c7`).

## Runtime Capture Width & Sample Rate Switching

PVLA exposes all **16 logic channels (`D0`–`D15`)** and switches capture width and sample rate dynamically at runtime via `CFG` (`0x03`) — no bitstream rebuild required. Selecting a sample rate in PulseView or `sigrok-cli-pvla` automatically configures the FPGA mode and divider:

| Sample Rate | Capture Width | Active Channels | Packing (`spw`) | Max BRAM Window (16 RAMB36) | `CFG` Mode / Div |
|---|---|---|---|---|---|
| **400 MHz** | 4-bit | `D0`–`D3` | 8 samples / 32-bit word | 131,072 samples | `width_mode=1`, `rate_div=0` |
| **200 MHz** | 8-bit | `D0`–`D7` | 4 samples / 32-bit word | 65,536 samples | `width_mode=0`, `rate_div=0` |
| **100 MHz** | 16-bit | `D0`–`D15` | 2 samples / 32-bit word | 32,768 samples | `width_mode=2`, `rate_div=0` |
| **50 MHz** | 16-bit | `D0`–`D15` | 2 samples / 32-bit word | 32,768 samples | `width_mode=2`, `rate_div=1` |
| **25 MHz** | 16-bit | `D0`–`D15` | 2 samples / 32-bit word | 32,768 samples | `width_mode=2`, `rate_div=2` |
| **10 MHz** | 16-bit | `D0`–`D15` | 2 samples / 32-bit word | 32,768 samples | `width_mode=2`, `rate_div=3` |

Example `sigrok-cli-pvla` commands across all three width modes:

```bash
# 4-bit @ 400 MS/s with hardware trigger on D0..D3
sigrok-cli-pvla -d pvla --config samplerate=400M:captureratio=50 --triggers D0=1,D1=1,D2=0,D3=1 --samples 16384 -o cap_400m.sr

# 8-bit @ 200 MS/s with hardware trigger on D0..D7
sigrok-cli-pvla -d pvla --config samplerate=200M:captureratio=50 --triggers D0=0,D1=1,D2=0,D3=1,D4=1,D5=0,D6=1,D7=0 --samples 16384 -o cap_200m.sr

# 16-bit @ 100 MS/s with hardware trigger including upper channels D8..D15
sigrok-cli-pvla -d pvla --config samplerate=100M:captureratio=50 --triggers D0=1,D8=1 --samples 16384 -o cap_100m.sr

# 16-bit @ 10 MS/s divider rate
sigrok-cli-pvla -d pvla --config samplerate=10M --samples 8192 -o cap_10m.sr
```

## Overview and hardware capabilities

| Feature | Detail |
|---|---|
| Sequential stages | 1–4 stages (`C_TRIG_STAGES`, default 4). Stage *N+1* is only evaluated after stage *N* has completed. |
| Per-channel condition | `x` don't care, `0` low, `1` high, `r` rising, `f` falling, `e` either edge. All conditioned channels in a stage must match on the same sample. |
| Pulse-width qualification | Per stage, `pulse_min` / `pulse_max` in **sample clocks**, 16-bit counters, **0–65535**. See below. |
| Immediate | `immediate` (or `n_stages = 0`) fires on the first valid sample after ARM. |
| Pre-trigger | Circular BRAM, `C_PRETRIG_BRAM` RAMB36 (4–40, default **16 = 64 KiB** = 16,384 × 32-bit words). At 8-bit (4 samples/word) that is 65,536 samples; the pre-trigger depth actually kept is at most **65,532** samples (fill − 1 word). |
| Window | Dump = pre-trigger samples + trigger word + post-trigger samples. The capture freezes after the post-trigger count and stops; it does not stream forever. |
| Trigger position | The FPGA reports a buffer-relative `trigger_index`; the driver emits the trigger marker there. |

Edges need a previous sample, so an edge condition cannot match on the very
first sample after ARM. Level-only conditions can.

### Pulse-width rules (from `ip/pvla/hdl/pvla_seq_trigger.v`)

The pulse width is the number of consecutive samples for which the stage
condition is true.

| `pulse_min` | `pulse_max` | Stage completes when |
|---|---|---|
| 0 | 0 | The condition is true on one sample (no qualification). |
| > 0 | 0 | The condition has stayed true for at least `pulse_min` samples (fires while still true). |
| any | > 0 | The condition **ends** (goes false) and its length was ≥ `pulse_min` and ≤ `pulse_max`. |

- If a qualified pulse ends **shorter than `pulse_min`**, only that stage
  restarts (the sequence stays on the same stage).
- If a qualified pulse runs **longer than `pulse_max`**, the **whole
  sequence resets to stage 0**.
- The counter saturates at 65535.

At 200 MS/s one sample clock is 5 ns, so 65535 samples ≈ 327.7 µs.

### Pt V2 (PT_ALPHA) LEDs

| LED | Pin | Meaning |
|---|---|---|
| `led[0]` | `P19` | **ID 2 blink pattern (2 quick blinks, 0.5 s off)**, repeating |
| `led[1]` | `P20` | MMCM lock (solid on when locked) |
| `led[2]` | `T21` | Armed |
| `led[3]` | `R19` | Triggered |
| `led[4..7]` | `V22, U21, T20, W20` | Build version, LSB on `led[4]`. Version 1 = `led[4]` on, `led[5..7]` off |

> Note: the RTL committed at `425f7c7` (`examples/pt-alpha-catalog-ip/rtl/pvla_pt_alpha_top.v`)
> still drives `led[0]` as a 1.00 Hz heartbeat. The ID 2 blink pattern is the
> new convention; a board loaded with the `425f7c7` bitstream blinks 1 Hz until
> an ID-2 bitstream is built and SRAM-loaded.

## Which trigger wins (precedence)

The `pvla` libsigrok driver builds the FPGA `CFG` on every Run from two
sources: the **session channel triggers** (PulseView channel triggers, or
`sigrok-cli --triggers`) and the **recipe file**.

Recipe file location, in order:

1. `$PVLA_TRIGGER_RECIPE` if set and non-empty
2. `$XDG_DATA_HOME/pulseview/pvla-trigger-recipe.json`
3. `~/.local/share/pulseview/pvla-trigger-recipe.json`

A recipe only counts if it actually defines something:

- `"immediate": true` → immediate capture (checked first, stages ignored), or
- `"hw_stages"` non-empty and `"hw_enable"` true (default) → those stages, or
- `"protocol"` is `i2c`/`spi`/`uart`/`parallel` → immediate (decoder matching is host-side only), or
- `"hw_enable": false` with `"protocol": "pattern"` → one level stage built from the `pattern` byte.

An older recipe without `hw_stages` and with `"protocol": "pattern"` is ignored.

Then, on Run:

| Session channel triggers set? | Active recipe? | Result |
|---|---|---|
| Yes | No | Channel triggers become the stages (up to 4). |
| Yes | Yes | **Channel triggers win** for the channel conditions and stage count. The recipe only contributes `pulse_min`/`pulse_max` for the overlapping stages, and its `trigger_line_pct`. |
| No | Yes | Recipe stages (or recipe immediate) are used. |
| No | No | **Immediate**: fires on the first sample. |

**Capture ratio:** starts from the device **Capture ratio** (default 50). If a
recipe is active, its `trigger_line_pct` (or `capture_ratio`) **overrides**
the device setting, even when channel triggers win.

Window math: `pre = window × pct / 100`, `post = window − pre − 1`, where
`window` is the sample limit (default 65,536 if no limit is set, clamped to
4…65,536). In immediate mode `pre = 0` and the post-trigger count is the
requested sample count.

**To reset a saved recipe** so a plain Run behaves as expected, move or delete it:

```bash
mv ~/.local/share/pulseview/pvla-trigger-recipe.json ~/pvla-trigger-recipe.json.bak
```

The PulseView popup has no "clear" button; saving again overwrites the file.
Note that the popup always writes the default path, while the driver reads
`$PVLA_TRIGGER_RECIPE` first if it is set.

## 1. PulseView GUI (`pulseview-pvla`)

1. Launch **PulseView PVLA** from the Jetson desktop
   (`~/Desktop/pulseview-pvla.desktop`) or run `pulseview-pvla` in a terminal.
   It passes `-c`, so the previous session is not restored (the recipe file is
   still read by the driver).
2. **Connect to Device → Scan**, choose **PVLA Alchitry Au V2 Ft+**.
3. Set the sample rate (driver lists 25/50/100/200 MHz, default 200 MHz; the
   FPGA rate is fixed by the bitstream, 200 MHz for 8-bit) and the sample count.
4. **Channel triggers:** click a channel's trigger control on **D0–D7** and pick
   `0`, `1`, `r`, `f`, or `e`.
5. **Pre-trigger ratio:** open the device configuration and set
   **Capture ratio** (0–100, default 50). Remember an active recipe's
   `trigger_line_pct` overrides it.
6. **Multi-stage / pulse width:** click the **Pattern / decoder trigger (PVLA)**
   toolbar button (shown only when the `pvla` device is connected). In the
   **PVLA pattern / decoder trigger** window:
   - **Trigger line** slider 0–100 %.
   - **Use pattern (trigger on Protocol / Hex-Dec value)** checkbox (`use_pattern`): mutually exclusive with FPGA stages. Saving writes one hardware level stage built from the pattern value, masked to the active width (4-bit: D0–D3; 8/16-bit: D0–D7, D8–D15 ignored), with `hw_enable: true` and `use_pattern: true`, so Run triggers the FPGA on that value.
   - **Use FPGA stages (1–4 sequential stages)** checkbox (`hw_enable`).
   - With **neither** box checked, **Save** removes the recipe file, so normal PulseView channel triggers apply.
   - **FPGA stages** 1–4, rows **S0–S3**, each with D0–D7 tokens `x 0 1 r f e`,
     **pmin** and **pmax**.
   - **Save** writes `~/.local/share/pulseview/pvla-trigger-recipe.json`.

   The popup has no immediate-mode control. For immediate capture, leave all
   channel triggers unset and remove the recipe file.
7. **Run.** The driver sends `ABORT`+`QUERY` (clears leftovers), then
   `CFG 0x03`+`QUERY`, then `ARM 0x01`. When the window is captured it is
   delivered and the hardware trigger marker is drawn as a dashed line at
   `trigger_index`. The capture stops by itself.
8. **Stop** sends `ABORT 0x00` + `QUERY 0x02`, so the next Run starts clean.

Decoder protocols (I2C/SPI/UART/Parallel) in the popup are host-side match
recipes only; they do not program the FPGA trigger.

## 2. Command-line captures (`sigrok-cli-pvla`)

Scan:

```bash
sigrok-cli-pvla -d pvla --scan
```

Immediate capture (no channel triggers, no active recipe):

```bash
PVLA_TRIGGER_RECIPE=/nonexistent sigrok-cli-pvla -d pvla \
  --config samplerate=200000000 --samples 20000 -o immediate.sr
```

Single-stage rising edge on D0, 50 % pre-trigger:

```bash
PVLA_TRIGGER_RECIPE=/nonexistent sigrok-cli-pvla -d pvla \
  --config samplerate=200000000:captureratio=50 --samples 20000 \
  --triggers D0=r -o d0-rise.sr
```

4-stage sequential trigger from a recipe (no `--triggers`, so the recipe is used):

```bash
PVLA_TRIGGER_RECIPE=$PWD/recipe-4stage.json sigrok-cli-pvla -d pvla \
  --config samplerate=200000000 --samples 20000 -o seq4.sr
```

Pointing `PVLA_TRIGGER_RECIPE` at a missing file is a simple way to make sure
a saved GUI recipe does not interfere. Add `-l 3` to see the driver's
`CFG stages=… immediate=… pct=… pre=… post=…` log line.

### Recipe JSON schema

Written by the popup / applet (`version` 3). Only the keys below affect the
FPGA; the protocol/decoder fields are host-side.

| Key | Type | Meaning |
|---|---|---|
| `hw_stages` | array of 1–4 objects | Sequential stages, in order. |
| `hw_stages[].ch` | list of 8 tokens or a string like `"rxxxxxxx"` | D0 first. Tokens `x 0 1 r f e`. |
| `hw_stages[].pulse_min` | int 0–65535 | Minimum pulse length, sample clocks (default 0). |
| `hw_stages[].pulse_max` | int 0–65535 | Maximum pulse length, sample clocks (default 0 = no max). |
| `hw_enable` | bool | Default true. False ignores `hw_stages` (see precedence). |
| `trigger_line_pct` | int 0–100 | Pre-trigger percent; overrides Capture ratio when the recipe is active. |
| `immediate` | bool | Driver-only key: true forces immediate capture. The popup and applet never write it and drop it when they save. |
| `protocol`, `pattern` | string, object | `pattern` byte is used only when `hw_enable` is false. |

Immediate:

```json
{
  "version": 3,
  "driver": "pvla",
  "immediate": true,
  "trigger_line_pct": 50
}
```

4-stage sequential (D0 rising, then D1 high, then D2 falling, then D3 either edge):

```json
{
  "version": 3,
  "driver": "pvla",
  "protocol": "pattern",
  "trigger_line_pct": 50,
  "hw_enable": true,
  "hw_stages": [
    {"ch": ["r", "x", "x", "x", "x", "x", "x", "x"], "pulse_min": 0, "pulse_max": 0},
    {"ch": ["x", "1", "x", "x", "x", "x", "x", "x"], "pulse_min": 0, "pulse_max": 0},
    {"ch": ["x", "x", "f", "x", "x", "x", "x", "x"], "pulse_min": 0, "pulse_max": 0},
    {"ch": ["x", "x", "x", "e", "x", "x", "x", "x"], "pulse_min": 0, "pulse_max": 0}
  ]
}
```

Pulse-width qualified (D0 high for at least 10 samples, then D1 low for 4–20 samples):

```json
{
  "version": 3,
  "driver": "pvla",
  "protocol": "pattern",
  "trigger_line_pct": 25,
  "hw_enable": true,
  "hw_stages": [
    {"ch": "1xxxxxxx", "pulse_min": 10, "pulse_max": 0},
    {"ch": "x0xxxxxx", "pulse_min": 4, "pulse_max": 20}
  ]
}
```

## 3. Standalone Python host (`host/ft601-capture/ft601_capture.py`)

MIT tool, no libsigrok needed. Stage specs here are **8-bit pattern bytes**
(all 8 bits become level conditions), optionally with an edge suffix
`:rise`, `:fall`, or `:both`. The suffix adds that edge on **D0 only** and
keeps the byte's level conditions, so the D0 level bit must agree with the
edge (a rising edge ends high, so D0's level bit should be 1 or the stage
can never match). It has no per-channel
token syntax and no pulse-width option.

| Flag | Meaning |
|---|---|
| `--arm` | Use the hard-trigger path: `CFG`, `ARM`, read the window, `QUERY`. |
| `--immediate` | Immediate trigger (first sample after ARM). |
| `--pattern-byte N` | Single-stage 8-bit level match (default `0x54`). |
| `--stages 1..4` | Stage count when no `--stage`/`--stages-spec` is given; extra stages are don't-care. |
| `--stage SPEC` | Repeatable per-stage pattern, e.g. `--stage 0x20 --stage 0x40`. |
| `--stages-spec LIST` | Comma-separated stage patterns, e.g. `0x20,0x40:rise,0x60,0x80`. |
| `--pretrig N` | Pre-trigger samples (default 16384). |
| `--posttrig N` | Post-trigger samples (default 2048). |
| `--trig-pct N` | Trigger-line percent 0–100 (default 50), sent in the command words. |
| `--rate HZ` | Sample rate written into the `.sr` metadata (default 100000000). |
| `--sr FILE` | Write a sigrok v2 session PulseView can open. |
| `--query` | Send `QUERY`, print the 4 status words. |
| `--abort` | Send `ABORT`, then `QUERY`, print status. |

```bash
cd host/ft601-capture

# Single-stage level match on 0x54
python3 ft601_capture.py --backend d3xx --arm --pattern-byte 0x54 --trig-pct 50 \
    --pretrig 16384 --posttrig 2048 --sr /tmp/pvla-pattern.sr

# Immediate
python3 ft601_capture.py --backend d3xx --arm --immediate --sr /tmp/pvla-imm.sr

# 4 stages; stage 2 = byte 0x41 (D0 high) plus a rising edge on D0
python3 ft601_capture.py --backend d3xx --arm \
    --stages-spec 0x20,0x41:rise,0x60,0x80 --sr /tmp/pvla-seq4.sr

# Status / abort
python3 ft601_capture.py --backend d3xx --query
python3 ft601_capture.py --backend d3xx --abort
```

## 4. Bench setup and troubleshooting

**SRAM load only. Never QSPI, never flash.** Coordinate before programming the
shared Pt V2.

```bash
openFPGALoader --fpga-part xc7a100tfgg484 --write-sram ~/pvla-bitstreams/pvla_pt_alpha_top.bit
```

**4 KiB FT601 padding:** the FT601 releases IN data only in full 4 KiB blocks.
Use the padded bitstream from commit `425f7c7` or later together with the
matching `pvla` driver, which reads the padded status/dump blocks and strips
the padding. Older unpadded bitstreams leave `QUERY` status stuck in the
FT601 and cause `QUERY status short read` errors.

| Symptom | Check |
|---|---|
| Capture ratio or pulse widths differ from what you set, or a plain Run uses unexpected stages | Stale `~/.local/share/pulseview/pvla-trigger-recipe.json` (or `$PVLA_TRIGGER_RECIPE`). Inspect it, or move it away. |
| Capture triggers immediately | No channel triggers and no active recipe → immediate by design. |
| Device not listed | `lsusb \| grep 0403` should show `0403:601f` (FT601) and `0403:6010` (FT2232 JTAG). |
| Wrong image loaded | Check `led[0]` pattern and `led[4]` on. After a power cycle the board boots the flash image, not the SRAM image; SRAM-load again. |
| FT601 wedged | Do **not** use software USB resets (`authorized` toggle, `USBDEVFS_RESET`) or ad-hoc D3XX probe scripts; they have wedged the FT601 before. If it stops enumerating, unplug/replug the FT+ USB-C cable. |
