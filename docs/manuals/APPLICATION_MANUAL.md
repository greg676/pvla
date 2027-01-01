# PVLA Application Manual (Host Software)

This manual explains how to install the PVLA PulseView / libsigrok overlay and how to capture internal FPGA signals with it. It covers connecting, choosing the capture width and pre-trigger, setting hardware triggers, using the command line, reading captures, and fixing common problems.

The other two manuals are:

- [Hardware Manual](HARDWARE_MANUAL.md): boards, FT+ connection, reserved pins, LEDs, and SRAM loading.
- [Firmware Manual](FIRMWARE_MANUAL.md): the PVLA FPGA IP and the FT601 protocol.

## Contents

1. [Before you start](#1-before-you-start)
2. [Installing the PulseView overlay](#2-installing-the-pulseview-overlay)
3. [Launchers](#3-launchers)
4. [Connect and scan](#4-connect-and-scan)
5. [Width & Prefill dialog](#5-width--prefill-dialog)
6. [Trigger popup](#6-trigger-popup)
7. [Recipe JSON](#7-recipe-json)
8. [Command-line captures with sigrok-cli-pvla](#8-command-line-captures-with-sigrok-cli-pvla)
9. [Reading captures](#9-reading-captures)
10. [MIT Python host tools](#10-mit-python-host-tools)
11. [Troubleshooting and FAQ](#11-troubleshooting-and-faq)
12. [Related documents](#12-related-documents)

## 1. Before you start

- The FPGA must be loaded with a PVLA bitstream in **SRAM** (never flash). See the [Hardware Manual](HARDWARE_MANUAL.md#9-loading-a-bitstream-sram-only).
- `led[0]` should show the ID 2 blink pattern, and `led[1]` should be solid on.
- The FT+ USB cable must be connected. `lsusb | grep 0403` should show `0403:601f` (FT601) and `0403:6010` (FT2232 JTAG).

The overlay lives in [`drivers/libsigrok-pvla-gpl/`](../../drivers/libsigrok-pvla-gpl/) and is **GPL-3.0-or-later**. The rest of the repository, including the `host/` tools, is MIT.

## 2. Installing the PulseView overlay

These commands come from [`drivers/libsigrok-pvla-gpl/README.md`](../../drivers/libsigrok-pvla-gpl/README.md) and [`install-jetson.sh`](../../drivers/libsigrok-pvla-gpl/install-jetson.sh). They were verified on the Jetson Orin Nano.

1. Clone the repository and go into it:

   ```bash
   git clone https://github.com/greg676/pvla.git
   cd pvla
   ```

2. Run the driver tests (no hardware needed):

   ```bash
   make -C drivers/libsigrok-pvla-gpl test
   ```

3. Build and install libsigrok 0.5.2 with the `pvla` driver, plus the PulseView 0.4.2 overlay. The default install prefix is `~/.local/pvla-sigrok`:

   ```bash
   ./drivers/libsigrok-pvla-gpl/install-jetson.sh
   ```

   `install-jetson.sh` calls [`install-pulseview.sh`](../../drivers/libsigrok-pvla-gpl/install-pulseview.sh), which rebuilds PulseView 0.4.2 with PNG toolbar icons, the **Width & Prefill** button, and the **PVLA Trigger** popup. If that rebuild fails (missing Qt5, cmake, or libsigrokcxx), the distro PulseView is kept, but the PVLA buttons are missing.

4. Install the udev rule so the FT601 can be opened without root, then reload the rules:

   ```bash
   sudo cp drivers/libsigrok-pvla-gpl/udev/60-libsigrok-pvla.rules /etc/udev/rules.d/
   sudo udevadm control --reload-rules && sudo udevadm trigger
   ```

   The rule matches the FT601 `0403:601f` and the Sipeed `359f` IDs (`359f:0300`, `359f:3000`, `359f:3031`, `359f:3032`). It does not match the FT2232 JTAG device `0403:6010`.

5. Check that the driver sees the board:

   ```bash
   ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --scan
   ```

**Do not upgrade PulseView past 0.4.2** (`apt upgrade` can do this). The overlay is written for 0.4.2.

## 3. Launchers

| Launcher | What it does |
|---|---|
| [`pulseview-pvla`](../../drivers/libsigrok-pvla-gpl/pulseview-pvla) | Starts PulseView with the PVLA libsigrok. It passes `-c`, so the previous session is not restored. Prefers the rebuilt `~/.local/pvla-sigrok/bin/pulseview`. |
| [`sigrok-cli-pvla`](../../drivers/libsigrok-pvla-gpl/sigrok-cli-pvla) | Runs `sigrok-cli` with the PVLA libsigrok. |
| [`pvla-trigger/pvla-trigger-applet`](../../drivers/libsigrok-pvla-gpl/pvla-trigger/pvla-trigger-applet) | Standalone (undocked) trigger recipe editor. Options: `--driver`, `--recipe`, `--print-default`, `--self-test`, `--match-bytes`. |

Both launchers set `LD_LIBRARY_PATH` to the PVLA libsigrok and, if present, the D3XX library folder (`D3XX_DIR`, default `~/ft601-host/d3xx/unpack/linux-arm-v8`).

## 4. Connect and scan

1. Start PulseView:

   ```bash
   ./drivers/libsigrok-pvla-gpl/pulseview-pvla
   ```

2. Open **Connect to Device**, choose the driver **pvla**, and click **Scan**.
3. Select **PVLA Alchitry Au V2 Ft+**. This is the device name the driver reports, also on the Pt V2.
4. Click **OK**.

![Live PVLA capture in PulseView, 8-bit at 200 MHz, with the trigger marker](../images/pvla-pulseview-live.png)

The toolbar shows the device name, the sample count, the sample rate, and the PVLA buttons: **Width & Prefill** and the trigger button that opens **PVLA Trigger**.

## 5. Width & Prefill dialog

Click the **Width & Prefill** toolbar icon. The dialog title is **PVLA Capture Width & Prefill**.

![Width & Prefill dialog set to 4-bit at 400 MS/s](../images/pvla-ui-width.png)

1. Choose **Capture width / rate**:

   | Choice | Active channels |
   |---|---|
   | 4-bit @ 400 MS/s (D0–D3) | `D0`–`D3` |
   | 8-bit @ 200 MS/s (D0–D7) | `D0`–`D7` (default) |
   | 16-bit @ 100 MS/s (D0–D15) | `D0`–`D15` |
   | 16-bit @ 50 MS/s (D0–D15) | `D0`–`D15` |
   | 16-bit @ 25 MS/s (D0–D15) | `D0`–`D15` |
   | 16-bit @ 10 MS/s (D0–D15) | `D0`–`D15` |

2. Set **Pre-trigger / Prefill** from 0 to 100 %. This is the share of the capture window recorded before the trigger.
3. Click **Apply**.

The change is sent to the FPGA on the next Run. No rebuild is needed. The enabled channels in the main window and the Channels popup update automatically, and channels outside the active width are hidden. The sample-rate drop-down in the toolbar selects the same modes.

The window size follows the sample count. If no limit is set, the driver uses 65,536 samples, clamped to 4…65,536. The maximum window with the default 16 RAMB36 is 131,072 samples at 4-bit, 65,536 at 8-bit, and 32,768 at 16-bit.

## 6. Trigger popup

Click the PVLA trigger toolbar button. The window title shows the active width, for example **PVLA Trigger (8-bit, D0–D7)**.

![PVLA Trigger popup with Use pattern checked and value 0x54](../images/pvla-ui-trigger-pattern.png)

The status bar at the top shows either **PVLA Recipe ACTIVE** or **Normal PulseView triggers**.

### 6.1 Two ways to trigger

| Choice | What happens on Save | What happens on Run |
|---|---|---|
| **Use pattern (trigger on Protocol / Hex-Dec value)** | Writes one hardware level stage built from the pattern value, masked to the active width. | The FPGA triggers when the active channels equal that value. |
| **Use FPGA stages (1–4 sequential stages)** | Writes the stages `S0`–`S3` you set in the grid. | The FPGA waits for the stages in order. |
| Neither checked | Removes the recipe file. | Normal PulseView channel triggers and Capture ratio apply. |

The two boxes are mutually exclusive.

With **Use pattern**, enter the value in **Hex** or **Decimal** (for example `0x54` or `84`). In 4-bit mode the value is masked to `D0`–`D3`. In 8-bit and 16-bit modes it is masked to `D0`–`D7`, and `D8`–`D15` are ignored. The blue line under the grid shows what will be active on Run.

The **Protocol** list also offers i2c, spi, uart, and parallel. Decoder matching is done on the host only and does not program the FPGA trigger.

### 6.2 FPGA stage grid

Set **FPGA stages** to 1–4. Each row `S0`–`S3` has one drop-down per active channel, plus **pmin** and **pmax**.

| Symbol | Meaning | `sigrok-cli` / recipe token |
|---|---|---|
| — | Ignore (don't care) | `x` |
| 0 | Low | `0` |
| 1 | High | `1` |
| ↑ | Rising edge | `r` |
| ↓ | Falling edge | `f` |
| ↕ | Any edge | `e` |

**pmin** and **pmax** are pulse widths in sample clocks, 0–65535. See the [Firmware Manual](FIRMWARE_MANUAL.md#6-sequential-trigger) for the rules.

If every channel of stage 0 is **—**, the popup warns that Run will trigger immediately.

**Trigger line** sets the pre-trigger percentage stored in the recipe. When a recipe is active, this value overrides the **Pre-trigger / Prefill** setting.

### 6.3 Disable Recipe

**Disable Recipe** appears in the status bar when a recipe is saved. Click it to remove the recipe file, so normal PulseView channel triggers apply again.

### 6.4 Which trigger wins

| PulseView channel triggers set? | Saved recipe? | Result |
|---|---|---|
| Yes | No | Channel triggers become the stages (up to 4). |
| Yes | Yes | Channel triggers win for the channel conditions. The recipe only adds `pulse_min` / `pulse_max` and its trigger-line percent. |
| No | Yes | The recipe is used. |
| No | No | Immediate: triggers on the first sample. |

### 6.5 Run and Stop

1. Click **Run**. The driver clears leftovers (`ABORT` + `QUERY`), sends `CFG` + `QUERY`, then `ARM`.
2. When the trigger fires and the post-trigger samples are captured, the window is shown and a dashed trigger marker is drawn at the trigger position.
3. The capture stops by itself. **Stop** sends `ABORT` + `QUERY`.

![Earlier PVLA trigger popup layout, before the Use pattern and Disable Recipe changes](../images/pvla-pulseview-popup.png)

## 7. Recipe JSON

The popup saves to `~/.local/share/pulseview/pvla-trigger-recipe.json` (or `$XDG_DATA_HOME/pulseview/pvla-trigger-recipe.json`). The driver reads `$PVLA_TRIGGER_RECIPE` first if it is set.

| Key | Meaning |
|---|---|
| `version` | Recipe version (3). |
| `driver` | `"pvla"`. |
| `hw_stages` | 1–4 stages in order. Each has `ch`, `pulse_min`, `pulse_max`. |
| `hw_stages[].ch` | Channel tokens, `D0` first: `x 0 1 r f e`. A list or a string such as `"rxxxxxxx"`. |
| `hw_enable` | `true` to use `hw_stages`. |
| `use_pattern` | `true` when the stage was built from **Use pattern**. |
| `trigger_line_pct` | Pre-trigger percent, 0–100. Overrides Capture ratio while the recipe is active. |
| `immediate` | `true` forces an immediate capture. The popup never writes this key. |
| `protocol`, `pattern` | Pattern and decoder settings. |

Example: `D0` rising, then `D1` high, then `D2` falling, then `D3` any edge:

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

Example with pulse widths: `D0` high for at least 10 samples, then `D1` low for 4–20 samples:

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

To reset a saved recipe by hand:

```bash
mv ~/.local/share/pulseview/pvla-trigger-recipe.json ~/pvla-trigger-recipe.json.bak
```

## 8. Command-line captures with sigrok-cli-pvla

Scan:

```bash
./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --scan
```

4-bit @ 400 MS/s, trigger on `D0`–`D3` = `1011`:

```bash
./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=400M:captureratio=50 \
  --triggers D0=1,D1=1,D2=0,D3=1 --samples 16384 -o cap_400m.sr
```

8-bit @ 200 MS/s, trigger on `D0`–`D7`:

```bash
./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=200M:captureratio=50 \
  --triggers D0=0,D1=1,D2=0,D3=1,D4=1,D5=0,D6=1,D7=0 --samples 16384 -o cap_200m.sr
```

16-bit @ 100 MS/s, trigger on `D0` and `D8` high:

```bash
./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=100M:captureratio=50 \
  --triggers D0=1,D8=1 --samples 16384 -o cap_100m.sr
```

16-bit @ 10 MS/s:

```bash
./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=10M --samples 8192 -o cap_10m.sr
```

Immediate capture, ignoring any saved GUI recipe:

```bash
PVLA_TRIGGER_RECIPE=/nonexistent ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla \
  --config samplerate=200000000 --samples 20000 -o immediate.sr
```

Single rising edge on `D0`:

```bash
PVLA_TRIGGER_RECIPE=/nonexistent ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla \
  --config samplerate=200000000:captureratio=50 --samples 20000 --triggers D0=r -o d0-rise.sr
```

Use a recipe file:

```bash
PVLA_TRIGGER_RECIPE=$PWD/recipe-4stage.json ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla \
  --config samplerate=200000000 --samples 20000 -o seq4.sr
```

Add `-l 3` to see the driver's `CFG stages=… immediate=… pct=… pre=… post=…` log line.

## 9. Reading captures

- The `.sr` files are sigrok session files. Open them in PulseView with **Open**.
- Each bit of `probe_i` is one channel: bit *n* is `Dn`.
- The dashed vertical line is the hardware trigger position reported by the FPGA.
- In the BD counter demo, the counter is clocked by `ft_clk` (100 MHz), so at 16-bit @ 100 MS/s every sample is the previous one plus 1; at 8-bit @ 200 MS/s each value lasts 2 samples; at 4-bit @ 400 MS/s each value lasts 4 samples.
- Stock decoders (Parallel, UART, I2C, SPI) can be added with **Add protocol decoder**. The overlay also includes a `pvla_counter` decoder.

![Schematic annotated capture with pre-trigger area, trigger marker, and post-trigger area](../images/manuals/09-annotated-capture.png)

[Edit in Lucid](https://lucid.app/lucidchart/0864ea18-8d9c-4910-88c0-09b8d34ea6cf/edit) — page “9 Annotated capture”.

## 10. MIT Python host tools

These tools do not need libsigrok. They are in [`host/`](../../host/).

| Tool | Purpose |
|---|---|
| [`host/ft601-capture/ft601_capture.py`](../../host/ft601-capture/ft601_capture.py) | Capture, ARM/QUERY/ABORT, and export a `.sr` file. |
| [`host/ft601-capture/pvla_protocol.py`](../../host/ft601-capture/pvla_protocol.py) | Protocol helpers (CFG packing, status unpacking). |
| [`host/ft601-loopback/`](../../host/ft601-loopback/) | FT601 loopback checker. |
| [`host/trigger/`](../../host/trigger/) | One-shot pattern / decoder recipe applet. |

Self-test without USB:

```bash
python3 host/ft601-capture/ft601_capture.py --self-test
```

Capture with a single-stage level match on `0x54`:

```bash
cd host/ft601-capture
python3 ft601_capture.py --backend d3xx --arm --pattern-byte 0x54 --trig-pct 50 \
    --pretrig 16384 --posttrig 2048 --sr /tmp/pvla-pattern.sr
```

Other useful options:

| Option | Meaning |
|---|---|
| `--immediate` | Trigger on the first sample after ARM. |
| `--stages 1..4` | Number of stages. |
| `--stage SPEC` | One stage pattern, repeatable. |
| `--stages-spec LIST` | Comma-separated stages, for example `0x20,0x41:rise,0x60,0x80`. |
| `--query` | Print the status words. |
| `--abort` | Stop, then print status. |
| `--rate HZ` | Sample rate written into the `.sr` metadata (default 100000000). |

Stage specs in this tool are 8-bit pattern bytes, optionally followed by `:rise`, `:fall`, or `:both`, which adds that edge on `D0` only. The tool has no pulse-width option, and it does not set the runtime width, so it captures in 8-bit mode. Use PulseView or `sigrok-cli-pvla` for 4-bit and 16-bit captures.

## 11. Troubleshooting and FAQ

| Symptom | What to check |
|---|---|
| `pvla` device not listed | `lsusb \| grep 0403` should show `0403:601f`. Check the udev rule and that `led[1]` is on. |
| `QUERY status short read` | The bitstream and driver must both support 4 KiB padding. Use a current bitstream (commit `425f7c7` or later). |
| Capture triggers immediately | No channel triggers and no active recipe means immediate, by design. Or every stage 0 channel is **—**. |
| Capture ratio or stages differ from what you set | A saved recipe is active. Check `~/.local/share/pulseview/pvla-trigger-recipe.json` or `$PVLA_TRIGGER_RECIPE`, or click **Disable Recipe**. |
| Wrong image loaded | Check the `led[0]` pattern. After a power cycle the board runs its flash image; load PVLA into SRAM again. |
| FT601 stops responding | Do **not** use software USB resets or ad-hoc D3XX probe scripts. |
| Toolbar buttons missing | The PulseView 0.4.2 rebuild did not run. Re-run `install-jetson.sh` and check its output. |
| PulseView was upgraded | Keep PulseView at 0.4.2. |

**Can I change width without rebuilding?** Yes, from the Width & Prefill dialog or the sample-rate list.

**Does PVLA need DDR3?** No. It uses BRAM only.

**Can I use the MIT tools without the GPL overlay?** Yes. `host/ft601-capture/ft601_capture.py` writes `.sr` files that PulseView can open.

## 12. Related documents

- [Hardware Manual](HARDWARE_MANUAL.md)
- [Firmware Manual](FIRMWARE_MANUAL.md)
- [docs/TRIGGERING.md](../TRIGGERING.md)
- [docs/HOST.md](../HOST.md)
- [drivers/libsigrok-pvla-gpl/README.md](../../drivers/libsigrok-pvla-gpl/README.md)
- [Root README: install and use guide](../../README.md)
