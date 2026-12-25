# Changelog

## Unreleased

- Catalog IP sample clock is a wizard-constant pick of the MMCM BUFG (4/8/16 ch → 400/200/100 MHz). Removed the `BUFG → BUFGMUX → BUFGMUX` tree that failed Artix-7 Place 30-120.
- 4-stage sequential fabric trigger (levels, edges, pulse widths) and circular pre-trigger BRAM (`C_PRETRIG_BRAM`, default 16 RAMB36 / 64 KiB).
- Host OUT `CFG` / `ARM` / `QUERY` / `ABORT`, CLI wiring, and PulseView `.sr` trigger metadata.
- Wizard parameters `C_PRETRIG_BRAM` and `C_TRIG_STAGES`.

## 0.1.0 — 2026-12-24

Standalone PVLA repository extracted from `greg676/vivado_neorv32`.

### Integrated

- Tag `pvla` (`ed6d0fa`) snapshot: live 8-ch @ 200 MS/s capture notes, PulseView host overlay, trigger applet.
- PR #38: occupancy dump (`queued >= 1024`), wrapping packed counter, 8-ch @ 200 MS/s baseline.
- PR #32: visible 4/8/16-bit USB word packer and 400/200/100 MS/s wizard rates.
- PR #20 / #31: Vivado catalog IP packaging and `component.xml` schema fixes.
- PR #44: Au V2 Block Design clock/reset autoconnect, board files, sysclk XDCs.
- PR #42: 8-bit fabric pattern compare, FT601 OUT ARM/QUERY, status IN, clean stop after a 4 KiB dump.
- PR #34 / #39: libsigrok `pvla` driver, PulseView 0.4.2 overlay, one-shot pattern/decoder trigger applet.
- PR #30: MIT `LICENSE` for the core tree.

### Isolated

- GPL-3 Sipeed `sipeed-slogic-analyzer` sources and the libsigrok overlay moved to `drivers/libsigrok-pvla-gpl/` with `LICENSE-GPLv3`.

### Left out of this tree

- NeoRV32 SoC sources, EBAZ4205 / AUZ010 board ports, and Pt MIG7 DDR3 capture experiments.
- PR #36 pre-trigger BRAM slider and closed PR #4 edge-trigger / circular pre-trigger (reusable later; see `docs/ROADMAP.md`).
- PR #42 bitstream has not been SRAM-loaded; Verilog review is still required.
