# PVLA Hardware Manual

PVLA is a PulseView logic analyzer that lives **inside** your FPGA design. It watches up to 16 internal signals and sends the captured samples to a PC over an Alchitry **FT+** board (an FTDI FT601 USB 3 bridge). This manual covers the hardware side: which boards are supported, how the FT+ connects, which pins PVLA reserves, what the LEDs mean, how to load a bitstream safely, and what to check when something does not work.

The other two manuals are:

- [Firmware Manual](FIRMWARE_MANUAL.md): the PVLA FPGA IP, its clocking, capture pipeline, trigger, and FT601 protocol.
- [Application Manual](APPLICATION_MANUAL.md): installing and using PulseView, `sigrok-cli-pvla`, and the host tools.

## Contents

1. [Supported boards](#1-supported-boards)
2. [What you need](#2-what-you-need)
3. [The FT+ and the Bank A / Bank B connectors](#3-the-ft-and-the-bank-a--bank-b-connectors)
4. [Reserved pin map](#4-reserved-pin-map)
5. [Clocks and reset](#5-clocks-and-reset)
6. [LED legend](#6-led-legend)
7. [USB IDs](#7-usb-ids)
8. [Power and cabling](#8-power-and-cabling)
9. [Loading a bitstream (SRAM only)](#9-loading-a-bitstream-sram-only)
10. [Hardware troubleshooting](#10-hardware-troubleshooting)
11. [Related documents](#11-related-documents)

![PVLA system overview: user FPGA design, PVLA IP, FT+ FT601, USB 3 cable, host PC running PulseView](../images/manuals/01-system-overview.png)

[Edit in Lucid](https://lucid.app/lucidchart/9ea1a314-0e40-4ae7-b8f9-172b8219f444/edit) — page “1 System overview”.

## 1. Supported boards

| Board | FPGA | Pinout name | `ft_data[0]` | Status |
|---|---|---|---|---|
| First-batch Alchitry Pt V2 | `xc7a100tfgg484-2` | `PT_ALPHA` (`C_BOARD = 0`) | `AB13` | **Tested.** All PVLA bench captures were made on this board. |
| Production Alchitry Pt V2 | `xc7a100tfgg484-2` | `PT_V2` (`C_BOARD = 1`) | `R14` | Pin map is in the repo (`ip/pvla/xdc/ftplus_ft601_pt_v2.xdc`), but **not hardware-tested** with PVLA. |
| Alchitry Au V2 | `xc7a35tftg256-1` (Vivado IP) / `xc7a35tftg256-2` (Alchitry Labs) | `AU_V2` (`C_BOARD = 2`, the IP default) | `T8` | **Build-verified** (Vivado 2025.2 catalog IP & Alchitry Labs 2.0.64 Lucid, 36/36 IOBUFs, 0 `Place 30-120`); original 8-ch bench bring-up board. v1.0 runtime-switching bitstream not yet re-tested on Au V2 hardware. |

The first-batch and production Pt V2 differ **only** in `ft_data[13:0]`. The control, byte-enable, clock, and `ft_data[31:14]` pins are the same. The full comparison is in [section 4](#4-reserved-pin-map).

Alchitry Labs names the first-batch pinout `PINOUT(PT_ALPHA)` and the production pinout `PINOUT(V2)`. The two revisions put the low FT+ data bits on different FPGA pins, so each board needs its own constraint file.

**How to tell which board you have:** check the product label or your order. If you are not sure, start with the `PT_ALPHA` map only if the board is a first-batch unit. A wrong map gives no FT601 communication.

## 2. What you need

- An **Alchitry Pt V2** (first-batch `PT_ALPHA` is live-tested; production `PT_V2` is build-verified) or an **Alchitry Au V2** (`AU_V2`, build-verified in Vivado 2025.2 and Alchitry Labs 2.0.64).
- An Alchitry FT+ (FT601, USB ID `0403:601f`) mounted on the **top side** of the Pt V2.
- A USB cable from the Pt V2's onboard USB (USB-JTAG, `0403:6010`) to the PC, used to load bitstreams.
- A USB 3 cable from the FT+ to the PC, used for captures.
- A host computer. The bench host is an NVIDIA Jetson Orin Nano running Linux. Other Linux PCs are expected to work but have not been verified for this release.
- `openFPGALoader` (or Vivado Hardware Manager) for SRAM loading.

PVLA does **not** use the DDR3 memory and does **not** use the USB-JTAG link for sample data, so both stay free for your own design.

## 3. The FT+ and the Bank A / Bank B connectors

Both the Pt V2 and the Au V2 share the Alchitry V2 top-side element connectors: connector pins starting with **A** belong to **Bank A** (`A3`–`A78`, 52 pins) and pins starting with **B** belong to **Bank B** (`B3`–`B78`, 52 pins).

The FT+ is a wide element. Alchitry's own FT+ constraint file (`ft_plus_v2.acf`, `SIDE(TOP)`) puts:

- the FT601 clock, control signals, byte enables, and `ft_data[31:16]` on **Bank A** connector pins, and
- `ft_data[15:0]` on **Bank B** connector pins `B3`–`B24`.

So in practice:

- **Keep the Bank A connector clear of any other use.** All of its FT+ pins are needed by PVLA. (24 Bank A connector pins, `A45`–`A78`, are not used by the FT+; see below.)
- **Bank B is mostly free, but not completely.** The 16 Bank B pins `B3`–`B24` carry `ft_data[15:0]`. The other 36 Bank B connector pins are not used by PVLA and stay available for your own I/O or other boards.
- The pins on the **bottom-side** connectors of the Pt V2 go to different FPGA pins from the FT+ signals (checked against the Alchitry Labs 2.0.64 pin tables), so bottom-side boards do not share FPGA pins with the FT+. Whether a bottom board fits mechanically next to a top-mounted FT+ is not covered here.

> **Note on other PVLA documents:** the root README and [docs/PINOUT.md](../PINOUT.md) describe Bank B as unused by PVLA. The Labs pin tables show that `ft_data[15:0]` sits on Bank B connector pins `B3`–`B24`. Treat those 16 pins as reserved while the FT+ is fitted. `B27`–`B78` are free.

![Pt V2 top connector pin usage: Bank A FT+ pins, Bank B B3-B24 ft_data[15:0] reserved, Bank B B27-B78 free](../images/manuals/02-bank-a-bank-b-pins.png)

[Edit in Lucid](https://lucid.app/lucidchart/9ea1a314-0e40-4ae7-b8f9-172b8219f444/edit) — page “2 Bank A and Bank B pins”.

## 4. Reserved pin map

Sources: [`examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc`](../../examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc) (same pins as [`examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc`](../../examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc)), [`ip/pvla/xdc/ftplus_ft601_pt_alpha.xdc`](../../ip/pvla/xdc/ftplus_ft601_pt_alpha.xdc), and [`ip/pvla/xdc/ftplus_ft601_pt_v2.xdc`](../../ip/pvla/xdc/ftplus_ft601_pt_v2.xdc). The Alchitry connector pin names come from the pin tables built into Alchitry Labs 2.0.64. All pins are `LVCMOS33`.

The reference top constrains **54 pins**: 44 FT601 pins, `clk`, `rst_n`, and 8 LEDs.

| Signal | FPGA pin (PT_ALPHA) | Alchitry connector pin | FPGA pin (production PT_V2) | Direction | Function |
|---|---|---|---|---|---|
| `clk` | `W19` | `CLOCK` | `W19` | In | 100 MHz board oscillator |
| `rst_n` | `N15` | `RESET` | `N15` | In | Board reset button, active low |
| `led[0]` | `P19` | `LED0` | `P19` | Out | Blink ID 2 (2 quick blinks, 0.5 s off) |
| `led[1]` | `P20` | `LED1` | `P20` | Out | MMCM lock |
| `led[2]` | `T21` | `LED2` | `T21` | Out | Armed |
| `led[3]` | `R19` | `LED3` | `R19` | Out | Triggered |
| `led[4]` | `V22` | `LED4` | `V22` | Out | Build version bit 0 |
| `led[5]` | `U21` | `LED5` | `U21` | Out | Build version bit 1 |
| `led[6]` | `T20` | `LED6` | `T20` | Out | Build version bit 2 |
| `led[7]` | `W20` | `LED7` | `W20` | Out | Build version bit 3 |
| `ft_clk` | `H4` | `A41` | `H4` | In | FT601 100 MHz clock |
| `ft_wakeup` | `AB22` | `A3` | `AB22` | Out | FT601 wakeup |
| `ft_reset` | `AB21` | `A5` | `AB21` | Out | FT601 reset (active low) |
| `ft_rxf` | `N2` | `A10` | `N2` | In | FT601 RXF# (FPGA can read) |
| `ft_txe` | `P2` | `A12` | `P2` | In | FT601 TXE# (FPGA can write) |
| `ft_oe` | `AB18` | `A4` | `AB18` | Out | FT601 OE# (active low) |
| `ft_rd` | `AA18` | `A6` | `AA18` | Out | FT601 RD# (active low) |
| `ft_wr` | `E3` | `A9` | `E3` | Out | FT601 WR# (active low) |
| `ft_be[0]` | `M2` | `A15` | `M2` | Inout | FT601 byte enable 0 (bidirectional) |
| `ft_be[1]` | `M1` | `A18` | `M1` | Inout | FT601 byte enable 1 (bidirectional) |
| `ft_be[2]` | `L1` | `A16` | `L1` | Inout | FT601 byte enable 2 (bidirectional) |
| `ft_be[3]` | `F3` | `A11` | `F3` | Inout | FT601 byte enable 3 (bidirectional) |
| `ft_data[0]` | `AB13` | `B3` | **`R14`** | Inout | FT601 data bit 0 (bidirectional) |
| `ft_data[1]` | `AA13` | `B5` | **`P14`** | Inout | FT601 data bit 1 (bidirectional) |
| `ft_data[2]` | `AA11` | `B4` | **`R16`** | Inout | FT601 data bit 2 (bidirectional) |
| `ft_data[3]` | `AA10` | `B6` | **`P15`** | Inout | FT601 data bit 3 (bidirectional) |
| `ft_data[4]` | `AB12` | `B9` | **`R17`** | Inout | FT601 data bit 4 (bidirectional) |
| `ft_data[5]` | `AB11` | `B11` | **`P16`** | Inout | FT601 data bit 5 (bidirectional) |
| `ft_data[6]` | `Y14` | `B10` | **`P17`** | Inout | FT601 data bit 6 (bidirectional) |
| `ft_data[7]` | `W14` | `B12` | **`N17`** | Inout | FT601 data bit 7 (bidirectional) |
| `ft_data[8]` | `AB15` | `B15` | **`W17`** | Inout | FT601 data bit 8 (bidirectional) |
| `ft_data[9]` | `AA15` | `B17` | **`V17`** | Inout | FT601 data bit 9 (bidirectional) |
| `ft_data[10]` | `W16` | `B16` | **`T18`** | Inout | FT601 data bit 10 (bidirectional) |
| `ft_data[11]` | `W15` | `B18` | **`R18`** | Inout | FT601 data bit 11 (bidirectional) |
| `ft_data[12]` | `AB17` | `B21` | **`AB20`** | Inout | FT601 data bit 12 (bidirectional) |
| `ft_data[13]` | `AB16` | `B23` | **`AA19`** | Inout | FT601 data bit 13 (bidirectional) |
| `ft_data[14]` | `V19` | `B22` | `V19` | Inout | FT601 data bit 14 (bidirectional) |
| `ft_data[15]` | `V18` | `B24` | `V18` | Inout | FT601 data bit 15 (bidirectional) |
| `ft_data[16]` | `G4` | `A39` | `G4` | Inout | FT601 data bit 16 (bidirectional) |
| `ft_data[17]` | `H3` | `A42` | `H3` | Inout | FT601 data bit 17 (bidirectional) |
| `ft_data[18]` | `G3` | `A40` | `G3` | Inout | FT601 data bit 18 (bidirectional) |
| `ft_data[19]` | `P5` | `A35` | `P5` | Inout | FT601 data bit 19 (bidirectional) |
| `ft_data[20]` | `P4` | `A33` | `P4` | Inout | FT601 data bit 20 (bidirectional) |
| `ft_data[21]` | `P6` | `A36` | `P6` | Inout | FT601 data bit 21 (bidirectional) |
| `ft_data[22]` | `N5` | `A34` | `N5` | Inout | FT601 data bit 22 (bidirectional) |
| `ft_data[23]` | `M6` | `A29` | `M6` | Inout | FT601 data bit 23 (bidirectional) |
| `ft_data[24]` | `M5` | `A27` | `M5` | Inout | FT601 data bit 24 (bidirectional) |
| `ft_data[25]` | `L5` | `A30` | `L5` | Inout | FT601 data bit 25 (bidirectional) |
| `ft_data[26]` | `L4` | `A28` | `L4` | Inout | FT601 data bit 26 (bidirectional) |
| `ft_data[27]` | `K6` | `A23` | `K6` | Inout | FT601 data bit 27 (bidirectional) |
| `ft_data[28]` | `J6` | `A21` | `J6` | Inout | FT601 data bit 28 (bidirectional) |
| `ft_data[29]` | `E2` | `A24` | `E2` | Inout | FT601 data bit 29 (bidirectional) |
| `ft_data[30]` | `D2` | `A22` | `D2` | Inout | FT601 data bit 30 (bidirectional) |
| `ft_data[31]` | `M3` | `A17` | `M3` | Inout | FT601 data bit 31 (bidirectional) |

Bold production pins are the ones that differ from the first-batch board. They are `ft_data[13:0]`.

### 4.1 Summary

| Group | Pins | Reserved? |
|---|---|---|
| FT601 (clock, control, BE, data) | 44 pins | **Yes.** Do not use them for anything else. |
| Board clock and reset | `W19`, `N15` | **Yes.** |
| Status LEDs | `P19`, `P20`, `T21`, `R19`, `V22`, `U21`, `T20`, `W20` | Optional. Your design can drive them differently, but every PVLA design should keep a visible LED ID. |
| Bank A connector pins not used by the FT+ | 24 pins: `A45`–`A78` | Electrically free, but the FT+ board is mounted over this connector. |
| Bank B connector pins not used by the FT+ | 36 pins: `B27`–`B78` | **Free** for your design. |
| Bank B connector pins used by the FT+ | 16 pins: `B3`–`B24` (`ft_data[15:0]`) | **Reserved.** |
| Control-header pins `C29`–`C36` | 8 pins | Not used by PVLA. |
| DDR3 and USB-JTAG | — | Not used by PVLA. |

On the production board the free Bank B pins are the same connector pins `B27`–`B78`, but they connect to different FPGA pins than on the first-batch board.

### 4.2 Probe pins

PVLA captures **internal** FPGA signals. You wire them to `probe_i[15:0]` inside your design, so no probe pins are needed. The optional file [`ip/pvla/xdc/br_bank_a_8ch.xdc`](../../ip/pvla/xdc/br_bank_a_8ch.xdc) (`C_INCLUDE_BR_XDC`, off by default) maps `probe_i[7:0]` to bottom Br Bank A pins. Leave it off for internal scoping.

## 5. Clocks and reset

| Signal | Pt V2 pin | Au V2 pin | Frequency | Use |
|---|---|---|---|---|
| `clk` | `W19` | `N14` | 100 MHz | Board oscillator. PVLA uses it for the FT601 reset timing and the LED blink. |
| `ft_clk` | `H4` | `D4` | 100 MHz | Clock from the FT601. PVLA's single MMCM makes 100, 200, and 400 MHz from it. If `ft_clk` is missing, `led[1]` stays off. |
| `rst_n` | `N15` | `P6` | — | Reset button, active low. |

The full 54-pin Au V2 map (`Bank A A3–A42`, `Bank B B3–B24` FT+ reserved, `Bank B B27–B78` 36 pins free) is in [docs/PINOUT.md](../PINOUT.md#pvla-reserved-pin-map--alchitry-au-v2-au_v2).

See the [Firmware Manual](FIRMWARE_MANUAL.md#3-clocking) for the clock tree.

## 6. LED legend

The LED mapping is defined by the example tops ([`examples/pt-alpha-catalog-ip/rtl/pvla_pt_alpha_top.v`](../../examples/pt-alpha-catalog-ip/rtl/pvla_pt_alpha_top.v) and [`examples/pt-alpha-bd-counter-demo/rtl/pvla_led_id2.v`](../../examples/pt-alpha-bd-counter-demo/rtl/pvla_led_id2.v)). The IP itself has no LED ports; it provides `status_o[7:0]` and `mmcm_locked_o`.

| LED | Pt V2 Pin | Au V2 Pin | Meaning |
|---|---|---|---|
| `led[0]` | `P19` | `K13` | **Blink ID 2**: 100 ms on, 100 ms off, 100 ms on, 500 ms off, repeating (800 ms cycle). This identifies the PVLA image. |
| `led[1]` | `P20` | `K12` | MMCM lock. Solid on when the FT601 clock is locked. |
| `led[2]` | `T21` | `L14` | Armed (`status_o[0]`). |
| `led[3]` | `R19` | `L13` | Triggered (`status_o[1]`). |
| `led[4..7]` | `V22`, `U21`, `T20`, `W20` | `M15`, `M14`, `M12`, `P14` | Build version `4'b0001`, lowest bit on `led[4]`. So `led[4]` is on and `led[5..7]` are off. |

![LED blink-ID 2 timing waveform over two cycles, with led[1..7] states](../images/manuals/03-led-blink-id-2.png)

[Edit in Lucid](https://lucid.app/lucidchart/9ea1a314-0e40-4ae7-b8f9-172b8219f444/edit) — page “3 LED blink-ID 2”.

## 7. USB IDs

| Device | USB ID | Purpose |
|---|---|---|
| Onboard FT2232 (USB-JTAG / UART) | `0403:6010` | Loading bitstreams over JTAG. Not used for samples. |
| FT+ FT601 | `0403:601f` | PVLA captures and commands. |

Check with:

```bash
lsusb | grep 0403
```

## 8. Power and cabling

The repository does not document a special power procedure. Use the normal Pt V2 power setup.

1. Mount the FT+ on the top side of the Pt V2 with the board powered off.
2. Connect the Pt V2 onboard USB to the PC (JTAG).
3. Connect the FT+ USB to the PC (captures). A USB 3 port is recommended for full speed; this is general FT601 advice and is not measured in the repo.
4. Power the Pt V2. It boots the design stored in QSPI flash. PVLA images are loaded into SRAM afterwards.

## 9. Loading a bitstream (SRAM only)

**Load to SRAM only. Never write QSPI flash.** Do not use `--write-flash`, `-f`, `.mcs`, or `write_cfgmem`. A power cycle clears an SRAM image and the board returns to its flash design.

Prebuilt bitstreams are on the [v1.0.0 release](https://github.com/greg676/pvla/releases/tag/v1.0.0): `pvla_counter_demo.bit` and `pvla_pt_alpha_runtime.bit`.

1. If the Pt V2 is shared with other work, make sure nobody else is using it before you load.
2. Load the bitstream into SRAM:

   ```bash
   # Alchitry Pt V2 (xc7a100t)
   openFPGALoader --fpga-part xc7a100tfgg484 --write-sram pvla_counter_demo.bit

   # Alchitry Au V2 (xc7a35t)
   openFPGALoader -b alchitry_au --write-sram pvla_au_v2_top.bit
   ```

   Or use the repo helper, which refuses a non-`xc7a100t` JTAG device and refuses flash arguments:

   ```bash
   examples/pt-alpha-catalog-ip/scripts/program_sram.sh <file.bit>
   ```

3. Check the LEDs: `led[0]` shows the ID 2 pattern and `led[1]` is solid on.
4. Check USB: `lsusb | grep 0403` shows `0403:6010` and `0403:601f`.

Then continue with the [Application Manual](APPLICATION_MANUAL.md).

## 10. Hardware troubleshooting

| Symptom | What to check |
|---|---|
| No LEDs light after loading | The SRAM load may have failed. Run `openFPGALoader --detect` and confirm an `xc7a100t` is found, then load again. |
| `led[0]` blinks, but not the ID 2 pattern | A different image is loaded, or an older PVLA build with a 1 Hz heartbeat. |
| `led[1]` is off | The MMCM is not locked. Check that the FT+ is seated and its USB cable is connected, because `ft_clk` comes from the FT601. |
| After a power cycle the LEDs look different | The board booted its flash design. Load the PVLA bitstream into SRAM again. |
| `0403:601f` is missing from `lsusb` | Check the FT+ seating and its USB cable. |
| Device is listed but captures fail | See the [Application Manual troubleshooting](APPLICATION_MANUAL.md#11-troubleshooting-and-faq). Do **not** use software USB resets (`authorized` toggles, `USBDEVFS_RESET`) or ad-hoc D3XX probe scripts; they have wedged the FT601 before. |
| Captures fail on a production Pt V2 | The production board needs the `PT_V2` pin map (`ft_data[0] = R14`). This combination is not hardware-tested. |
| Vivado build works but USB does not | Make sure all 36 FT601 `IOBUF`s survived synthesis. See the [Firmware Manual](FIRMWARE_MANUAL.md#8-build-flow). |

## 11. Related documents

- [Firmware Manual](FIRMWARE_MANUAL.md)
- [Application Manual](APPLICATION_MANUAL.md)
- [docs/PINOUT.md](../PINOUT.md)
- [docs/HARDWARE_SAFETY.md](../HARDWARE_SAFETY.md)
- [Root README: install and use guide](../../README.md)
