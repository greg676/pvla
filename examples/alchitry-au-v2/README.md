# Alchitry Au V2 + Ft+ Example

Current **PVLA catalog-IP** (`greg676:user:pvla:1.0`, `C_BOARD = 2 / AU_V2`) build for the **Alchitry Au V2** (`xc7a35tftg256-1` / `-2`) with an **Alchitry FT+** (FT601 USB3, `0403:601f`).

Supports the full runtime-switchable core: **4-bit @ 400 MS/s**, **8-bit @ 200 MS/s**, **16-bit @ 100 / 50 / 25 / 10 MS/s**, 4-stage sequential hardware triggers, 64 KiB circular pre-trigger BRAM (16 of 50 RAMB36 = 32%), and the ID-2 LED heartbeat (`led[0]` on `K13`).

**SRAM only. Never flash. Review the Verilog before the first load.** See [docs/HARDWARE_SAFETY.md](../../docs/HARDWARE_SAFETY.md).

## Quick Build (Vivado 2025.2 Catalog IP — Recommended)

From the repo root:

```bash
vivado -mode batch -source examples/alchitry-au-v2/tcl/build_au_v2_catalog.tcl
```

### Verified Build Results (`xc7a35tftg256-1`, Vivado 2025.2)

- **Timing:** WNS `+0.003 ns`, WHS `+0.052 ns`, WPWS `+0.345 ns` — **0 failing endpoints** across all clock domains including 400 MHz (`c2` `+0.266 ns`, `c2 -> c1` `+0.098 ns`), 200 MHz (`c1` `+0.003 ns`), and 100 MHz FT601 (`ft_clk` `+0.094 ns`).
- **IOBUFs:** `36 / 36` bidirectional FT601 pads (`ft_data[31:0]` + `ft_be[3:0]`), **0 `Place 30-120`**.
- **Utilization:** `1,372 / 20,800` LUTs (6.60%), `1,740 / 41,600` FFs (4.18%), `16 / 50` RAMB36 (32.00%), `1 / 5` MMCM.
- **Pin map:** FT+ uses Bank A `A3..A42` (28 pins) and Bank B `B3..B24` (16 pins); Bank B `B27..B78` (36 pins), DDR3, and USB-JTAG remain free. See [docs/PINOUT.md](../../docs/PINOUT.md).

## Load to SRAM Only

```bash
openFPGALoader -b alchitry_au --write-sram examples/alchitry-au-v2/bitstreams/pvla_au_v2_top.bit
# or use the SRAM-only wrapper:
examples/alchitry-au-v2/scripts/program_sram.sh examples/alchitry-au-v2/bitstreams/pvla_au_v2_top.bit
```

## Other Scripts in This Folder

- `tcl/pvla_bd_example.tcl` — Vivado Block Design example using `ip/boards/greg676/alchitry_au_v2/1.0`.
- `rtl/la/`, `rtl/ft601/`, `tcl/rebuild_la_capture.tcl` — Archived legacy bring-up RTL (pre-catalog-IP 8-ch @ 200 MS/s bench capture top). Use `tcl/build_au_v2_catalog.tcl` for current PVLA builds.
