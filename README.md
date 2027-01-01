# PVLA — PulseView Logic Analyzer IP for Alchitry Pt V2 & Au V2

Open-source **internal FPGA logic analyzer** IP (`greg676:user:pvla:1.0`). Drop one Vivado catalog block into your design instead of a Xilinx ILA, wire up to 16 internal fabric signals into `probe_i[15:0]`, and capture live triggered waveforms in **PulseView** at up to **400 MS/s** over the Alchitry FT+ USB3 bridge — BRAM only, keeping DDR3/MIG and USB-JTAG completely free.

![Live PVLA capture in PulseView at 200 MHz with hardware trigger marker](docs/images/pvla-pulseview-live.png)

- **Interactive Showcase, Implementation Slides & Tutorial:** [Open PVLA Showcase Page](https://greg676.github.io/pvla/)
- **Latest Release (Prebuilt Bitstreams & BD Demo Zip):** [PVLA v1.0.0](https://github.com/greg676/pvla/releases/tag/v1.0.0)
- **Deep-Dive Guides:** [Reserved Pin Map (`docs/PINOUT.md`)](docs/PINOUT.md) • [Hardware Triggering (`docs/TRIGGERING.md`)](docs/TRIGGERING.md) • [Hardware Safety (`docs/HARDWARE_SAFETY.md`)](docs/HARDWARE_SAFETY.md)

## Table of Contents

1. [Features & Runtime Modes](#features--runtime-modes)
2. [Hardware Needed (Bank A Reserved, Bank B Mostly Free)](#hardware-needed-bank-a-reserved-bank-b-mostly-free)
3. [Install — FPGA Side (Vivado BD, Lucid, or Prebuilt)](#install--fpga-side)
4. [Load to FPGA (SRAM Only)](#load-to-fpga-sram-only)
5. [Install — Host Side (PulseView 0.4.2 / libsigrok Overlay)](#install--host-side-pulseview-042--libsigrok-overlay)
6. [Use PVLA (PulseView GUI & CLI)](#use-pvla-pulseview-gui--cli)
7. [LED Legend](#led-legend)
8. [Troubleshooting & FAQ](#troubleshooting--faq)
9. [Repository Layout](#repository-layout)
10. [License](#license)

---

## Features & Runtime Modes

Switch capture width and sample rate **at runtime from PulseView** over FT601 `CFG` (`0x03`) — no bitstream rebuild required.

| Sample Rate | Capture Width | Active Channels | Packing | Max BRAM Window (16 RAMB36) | Runtime Switch |
|---|---|---|---|---|---|
| **400 MS/s** | 4-bit | `D0`–`D3` | 8 samples / 32-bit word | 131,072 samples | `width_mode=1, rate_div=0` |
| **200 MS/s** | 8-bit | `D0`–`D7` | 4 samples / 32-bit word | 65,536 samples | `width_mode=0, rate_div=0` |
| **100 MS/s** | 16-bit | `D0`–`D15` | 2 samples / 32-bit word | 32,768 samples | `width_mode=2, rate_div=0` |
| **50 / 25 / 10 MS/s** | 16-bit | `D0`–`D15` | 2 samples / 32-bit word | 32,768 samples | `width_mode=2, rate_div=1..3` |

- **Hardware triggers:** 1–4 sequential stages (`S0 → S3`), per-channel Ignore (`—`), Low (`0`), High (`1`), Rise (`↑`), Fall (`↓`), Any edge (`↕`), plus 16-bit pulse-width min/max (0–65,535 sample clocks) or single-click Hex/Dec pattern match.
- **Circular pre-trigger BRAM:** Default 16 RAMB36 (64 KiB) with 0–100% configurable prefill and clean stop-on-capture.
- **Small Artix-7 footprint (Vivado 2025.2, 36/36 FT601 `IOBUF`s, zero `Place 30-120`):**
  - **Alchitry Pt V2 (`xc7a100tfgg484-2`):** ~1,402 LUTs, ~1,709 FFs, 16/135 RAMB36, 1 MMCM, `WNS +0.066 ns` (runtime) / `+0.178 ns` (BD demo), `WHS +0.059..+0.070 ns`.
  - **Alchitry Au V2 (`xc7a35tftg256-1`):** 1,372 LUTs (6.6%), 1,740 FFs (4.2%), 16/50 RAMB36 (32%), 1 MMCM, `WNS +0.003 ns`, `WHS +0.052 ns` (and `WNS +0.322 ns` / `WHS +0.055 ns` via Alchitry Labs on `xc7a35tftg256-2`).

---

## Hardware Needed (Bank A Reserved, Bank B Mostly Free)

- **FPGA board (selectable via `C_BOARD`):**
  - **Alchitry Pt V2** — first-batch `PT_ALPHA` (`C_BOARD=0`, `xc7a100tfgg484-2`, `ft_data[0] = AB13`, live silicon verified) or production `PT_V2` (`C_BOARD=1`, `ft_data[0] = R14`, build verified).
  - **Alchitry Au V2** — `AU_V2` (`C_BOARD=2`, IP default, `xc7a35tftg256-1` / `-2`, `ft_data[0] = T8`, Vivado & Alchitry Labs build verified; earlier 8-ch bench bring-up board).
- **USB3 bridge:** **Alchitry FT+** (FT601 Sync 245, USB ID `0403:601f`) mounted on the Pt V2 **A-bank connector**.
- **Host:** Linux / NVIDIA Jetson Orin Nano (bench-verified). Standard x86_64 Linux is expected to work with the same overlay.

> **Pin reservation rule:** Because the FT+ board sits on the Pt V2 **A-bank connector**, designs that use PVLA **must keep Bank A clear of their own I/O**. **Bank B is mostly free, but pins B3 through B24 carry FT+ data lines while the FT+ is fitted.** Use Bank B `B27`–`B78` for your own I/O and stacked Alchitry boards. DDR3/MIG and onboard USB-JTAG (`0403:6010`) remain untouched.

| Pin Group | Pins | Xilinx IO Bank | Status |
|---|---|---|---|
| FT601 clock, 32-bit data, 4-bit BE, 7 ctrl | 44 pins (`H4`, `AB13..M3`, `M2..F3`, `N2..AB22`) | Banks 13, 14, 35 | **Reserved (Bank A + Bank B `B3`–`B24` / FT+)** |
| Board oscillator & reset | `clk` (`W19`), `rst_n` (`N15`) | Bank 14 | **Reserved (Onboard)** |
| Status LEDs | `led[0..7]` (`P19..W20`) | Bank 14 | **Optional** (user can free) |
| Bank B connector (`B27`–`B78`), DDR3, USB-JTAG | Au V2: FT+ uses Bank A `A3`–`A42` (28 pins) + Bank B `B3`–`B24` (16 pins); `B27`–`B78` (36 pins), DDR3, and `0403:6010` remain free. See `docs/PINOUT.md` for both Pt V2 and Au V2. | — | **Free for your design** |

Full 54-pin table: **[docs/PINOUT.md](docs/PINOUT.md)**.

---

## Install — FPGA Side

Choose the workflow that fits your project:

### Path A: Vivado 2025.2 IP Catalog & Block Design (Recommended)

1. Clone this repository:
   ```bash
   git clone https://github.com/greg676/pvla.git
   cd pvla
   ```
2. To build the complete working Block Design demo (`demo_signal_counter_0` → `pvla_0` + `pvla_led_id2_0`) in one command:
   ```bash
   # Alchitry Pt V2 (PT_ALPHA) Block Design demo
   vivado -mode batch -source examples/pt-alpha-bd-counter-demo/tcl/build_demo.tcl

   # Alchitry Au V2 (AU_V2, xc7a35tftg256-1) catalog-IP build
   vivado -mode batch -source examples/alchitry-au-v2/tcl/build_au_v2_catalog.tcl
   ```
   This creates `examples/pt-alpha-bd-counter-demo/vivado_project/pvla_counter_demo.xpr` and `bitstreams/pvla_counter_demo.bit`.
3. To drop PVLA into **your own** Vivado project:
   - Open **Settings → IP → Repository** and add `<repo>/ip`.
   - In your Block Design, add **PVLA** (`greg676:user:pvla:1.0`). Leave `C_INPUT_PATH = 1` (BD Fabric Probes) and `C_NUM_CH = 16` (`probe_i[15:0]` is permanently 16 bits wide; `C_NUM_CH` only sets the power-on default).
   - All 10 FT601 pins (including `ft_clk`) are grouped into one collapsible **`FT601`** bus interface (`greg676:interface:ft601:1.0`) promoted to a single external `/FT601` port. Wire up to 16 internal fabric signals to `pvla_0/probe_i[15:0]` (bit `n` = PulseView `Dn`), and add [`examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc`](examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc) (matches the `FT601_*` wrapper port names).
   - *Upgrading an existing BD:* run `update_ip_catalog -rebuild`, run `upgrade_ip`, remove the old loose `ft_*` ports, reconnect `pvla_0/FT601` as external `/FT601`, and update XDC port names to `FT601_*`.
   - Full step-by-step instructions with Vivado screenshots: [Vivado IP User Guide](docs/VIVADO_GUIDE.md).
   - Set **Global** synthesis on your Block Design so all 36 FT601 `IOBUF`s remain bidirectional:
     ```tcl
     set_property synth_checkpoint_mode None [get_files your_bd.bd]
     ```

### Path B: Alchitry Labs / Lucid HDL

Open **[examples/alchitry-labs-lucid/TUTORIAL.md](examples/alchitry-labs-lucid/TUTORIAL.md)** for the complete Alchitry Labs 2 (Lucid V2) project:
- `pvla_lucid_demo.alp` — **Alchitry Pt V2 100T** (default production `PINOUT(V2)`, plus included `constraint/ft_plus_v2_pt_alpha.acf` for first-batch `PT_ALPHA`).
- `pvla_lucid_demo_au_v2.alp` — **Alchitry Au V2** (`xc7a35tftg256-2`, build-verified with plain `alchitry build`: `WNS +0.322 ns`, `WHS +0.055 ns`, 36/36 IOBUFs).

### Path C: Prebuilt Bitstreams (Fastest Smoke Test)

Download ready-to-load bitstreams directly from **[Release v1.0.0](https://github.com/greg676/pvla/releases/tag/v1.0.0)**:
- `pvla_counter_demo.bit` — Vivado BD demo with an external-to-IP internal fabric 16-bit counter wired to `probe_i[15:0]`.
- `pvla_pt_alpha_runtime.bit` — Pt V2 (`PT_ALPHA`) catalog IP example using the built-in self-test counter.
- `pvla_au_v2_top.bit` — Alchitry Au V2 (`xc7a35tftg256-1`, `C_BOARD=2`) catalog IP bitstream (build-verified, WNS `+0.003 ns`, 36/36 IOBUFs).

---

## Load to FPGA (SRAM Only)

Always load bitstreams to **FPGA SRAM over JTAG** — **never flash / QSPI** (`--write-flash`, `.mcs`, or `write_cfgmem`). A power cycle cleanly restores the board. See [docs/HARDWARE_SAFETY.md](docs/HARDWARE_SAFETY.md).

```bash
# Alchitry Pt V2 (xc7a100t)
openFPGALoader --fpga-part xc7a100tfgg484 --write-sram pvla_counter_demo.bit

# Alchitry Au V2 (xc7a35t)
openFPGALoader -b alchitry_au --write-sram pvla_au_v2_top.bit
```

Verify `led[0]` (`P19`) blinks the ID 2 pattern (2 quick blinks, 0.5 s off) and `led[1]` (`P20`) is solid ON (MMCM locked). Both USB devices (`0403:6010` JTAG and `0403:601f` FT601) should appear in `lsusb`.

---

## Install — Host Side (PulseView 0.4.2 / libsigrok Overlay)

The PulseView 0.4.2 / libsigrok 0.5.2 overlay lives in `drivers/libsigrok-pvla-gpl/` (GPL-3.0-or-later, isolated from the MIT tree). Verified on NVIDIA Jetson Orin Nano Linux:

```bash
# 1. Run driver unit tests
make -C drivers/libsigrok-pvla-gpl test

# 2. Build & install the libsigrok + PulseView 0.4.2 overlay
./drivers/libsigrok-pvla-gpl/install-jetson.sh

# 3. Install udev rules for non-root FT601 access
sudo cp drivers/libsigrok-pvla-gpl/udev/60-libsigrok-pvla.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules && sudo udevadm trigger

# 4. Verify CLI scan sees the Pt V2 + FT+
./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --scan

# 5. Launch PulseView
./drivers/libsigrok-pvla-gpl/pulseview-pvla
```

> **Note:** Do not `apt upgrade` PulseView past **0.4.2**. Connect → Scan lists **PVLA Alchitry Au V2 Ft+**.

---

## Use PVLA (PulseView GUI & CLI)

1. **Pick Width & Prefill:** Click the **Width & Prefill** toolbar icon beside the trigger edge icon. Choose `4-bit @ 400 MS/s`, `8-bit @ 200 MS/s`, or `16-bit @ 100 / 50 / 25 / 10 MS/s` and set Pre-trigger `0–100%`. Active channels (`D0–D3`, `D0–D7`, or `D0–D15`) auto-sync in the main window and Channels popup.

![Width and Prefill dialog in PulseView](docs/images/pvla-ui-width.png)

2. **Configure a Hardware Trigger:** Click the trigger edge icon to open **PVLA Trigger**:
   - **Use pattern:** Trigger on a Hex or Decimal value across the active channels (e.g., `0x54` on `D0–D7`).
   - **Use FPGA stages:** Configure 1–4 sequential stages (`S0–S3`) using readable symbols (`—` Ignore, `0` Low, `1` High, `↑` Rise, `↓` Fall, `↕` Any edge) and optional 16-bit `pmin` / `pmax` pulse-width qualification.
   - **Normal PulseView triggers:** Click **Disable Recipe** (or uncheck both boxes and Save) to use standard PulseView per-channel triggers and Capture ratio.

![PVLA Trigger popup with Use pattern checked](docs/images/pvla-ui-trigger-pattern.png)

3. **Run & Inspect:** Click **Run**. PVLA sends `CFG (0x03)` + `ARM (0x01)`, captures the pre- and post-trigger window, reads `QUERY (0x02)`, and plots the waveform with the trigger marker. Click **Stop** anytime (`ABORT 0x00 + QUERY 0x02`) without wedging USB.

4. **CLI Capture Examples (`sigrok-cli-pvla`):**
   ```bash
   # 4-bit @ 400 MS/s triggered on D0..D3 = 0xB
   ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=400M:captureratio=50 --triggers D0=1,D1=1,D2=0,D3=1 --samples 16384 -o cap_400m.sr

   # 8-bit @ 200 MS/s triggered on D0..D7 = 0x5A
   ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=200M:captureratio=50 --triggers D0=0,D1=1,D2=0,D3=1,D4=1,D5=0,D6=1,D7=0 --samples 16384 -o cap_200m.sr

   # 16-bit @ 100 MS/s triggered on D0 & D8 high
   ./drivers/libsigrok-pvla-gpl/sigrok-cli-pvla -d pvla --config samplerate=100M:captureratio=50 --triggers D0=1,D8=1 --samples 16384 -o cap_100m.sr
   ```

Full trigger & recipe reference: **[docs/TRIGGERING.md](docs/TRIGGERING.md)**.

---

## LED Legend

| LED | Pt V2 Pin | Au V2 Pin | Meaning |
|---|---|---|---|
| `led[0]` | `P19` | `K13` | Heartbeat **ID 2**: 2 quick blinks (100 ms on/off/on), then 0.5 s off (800 ms cycle) |
| `led[1]` | `P20` | `K12` | MMCM locked (solid ON when `ft_clk` PLL is locked) |
| `led[2]` | `T21` | `L14` | Armed (waiting for hardware trigger) |
| `led[3]` | `R19` | `L13` | Triggered (capture fired / complete) |
| `led[4..7]` | `V22, U21, T20, W20` | `M15, M14, M12, P14` | 4-bit build version (optional — disconnect to free LEDs) |

---

## Troubleshooting & FAQ

- **Do I need DDR3 or MIG?** No. PVLA uses BRAM only (default 16 RAMB36 = 64 KiB).
- **Can I switch width and sample rate without rebuilding?** Yes — pick the mode in PulseView's Width & Prefill dialog or sample-rate dropdown.
- **`sigrok-cli-pvla --scan` does not see the board:** Verify `lsusb` shows `0403:601f`, re-check the udev rule in `/etc/udev/rules.d/60-libsigrok-pvla.rules`, and confirm `led[1]` (MMCM lock) is solid ON.
- **Vivado BD build breaks FT601 communication:** Check that your Block Design uses **Global** synthesis (`synth_checkpoint_mode None`) and `impl_1` reports exactly **36 `IOBUF`** cells (`ft_data[31:0]` + `ft_be[3:0]`).
- **Trigger fires immediately when a recipe is enabled:** Make sure at least one channel in Stage 0 is not `—` (Ignore), or click **Disable Recipe** to use normal PulseView triggers.
- **MIT-only self-tests (no Vivado, no USB):**
  ```bash
  python3 ip/pvla/scripts/check_pvla_ip.py
  python3 ip/pvla/scripts/tb_pvla_word_packer.py
  make -C sim/la test
  python3 host/ft601-capture/ft601_capture.py --self-test
  ```

---

## Repository Layout

| Path | Contents |
|---|---|
| [`ip/`](ip/) | Vivado catalog IP (`greg676:user:pvla:1.0`), RTL, IP wizard, XDCs |
| [`examples/pt-alpha-bd-counter-demo/`](examples/pt-alpha-bd-counter-demo/) | Self-contained Vivado 2025.2 Block Design demo (`demo_signal_counter_0` → `pvla_0`) |
| [`examples/pt-alpha-catalog-ip/`](examples/pt-alpha-catalog-ip/) | First-batch Pt V2 (`PT_ALPHA`) RTL-top catalog-IP example & constraints |
| [`examples/alchitry-au-v2/`](examples/alchitry-au-v2/) | Alchitry Au V2 (`xc7a35tftg256-1`) catalog-IP example, constraints & build script |
| [`examples/alchitry-labs-lucid/`](examples/alchitry-labs-lucid/) | Alchitry Labs 2 (Lucid V2) tutorial for Pt V2 (`pvla_lucid_demo.alp`) and Au V2 (`pvla_lucid_demo_au_v2.alp`) |
| [`drivers/libsigrok-pvla-gpl/`](drivers/libsigrok-pvla-gpl/) | Isolated **GPL-3.0-or-later** libsigrok + PulseView 0.4.2 overlay |
| [`host/`](host/) | MIT Python CLI capture, loopback, and `.sr` exporter |
| [`sim/`](sim/) | Icarus Verilog testbenches and packer golden checks |
| [`docs/`](docs/) | [PINOUT.md](docs/PINOUT.md), [TRIGGERING.md](docs/TRIGGERING.md), [HARDWARE_SAFETY.md](docs/HARDWARE_SAFETY.md), [VIVADO_GUIDE.md](docs/VIVADO_GUIDE.md), [VIVADO_IP_WIZARD.md](docs/VIVADO_IP_WIZARD.md), [ARCHITECTURE.md](docs/ARCHITECTURE.md) |

---

## Manuals

- [Hardware Manual](docs/manuals/HARDWARE_MANUAL.md) — boards, FT+ connection, reserved pins, LEDs, SRAM loading
- [Vivado IP User Guide](docs/VIVADO_GUIDE.md) — step-by-step Vivado 2025.2 walkthrough: IP catalog, wizard, block design with the single `FT601` bus, XDC, build, SRAM load, upgrade
- [Firmware Manual](docs/manuals/FIRMWARE_MANUAL.md) — PVLA IP parameters, clocking, runtime modes, trigger, FT601 protocol
- [Application Manual](docs/manuals/APPLICATION_MANUAL.md) — PulseView overlay install, Width & Prefill, triggers, CLI, host tools

## License

- **Core IP, RTL, Vivado wizard, examples, simulation, docs, and `host/` tools:** **MIT** ([LICENSE](LICENSE)).
- **PulseView / libsigrok overlay (`drivers/libsigrok-pvla-gpl/`):** **GPL-3.0-or-later** ([LICENSE-GPLv3](drivers/libsigrok-pvla-gpl/LICENSE-GPLv3)), strictly isolated from the MIT directories. Do not copy GPL files into `ip/`, `host/`, `sim/`, or `examples/`.

