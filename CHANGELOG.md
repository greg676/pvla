# Changelog

## Unreleased

- PT_ALPHA catalog-IP `led[0]` (`P19`) now shows the numbered LED ID 2 pattern (2 quick 100 ms blinks, then 0.5 s off, repeating) instead of the 1.00 Hz heartbeat, so each design on the shared Pt V2 is identified by its blink count.
- Added `docs/TRIGGERING.md`, a hardware-trigger guide for PulseView, `sigrok-cli-pvla`, and `host/ft601-capture/ft601_capture.py`.
- PT_ALPHA catalog-IP `led[0]` (`P19`) heartbeat slowed from 5.00 Hz to 1.00 Hz so it is clearly distinct from the 15 Hz Migen/NeoRV32 blink.
- GPL `pvla` libsigrok driver and PulseView 0.4.2 overlay send FPGA `CFG`/`ARM`/`QUERY`/`ABORT`, honor 1–4 hardware trigger stages and capture-ratio pre-trigger, emit `SR_DF_TRIGGER` at the dump index, and stop after the bounded BRAM window.
- Catalog IP sample clock is a wizard-constant pick of the MMCM BUFG (4/8/16 ch → 400/200/100 MHz). Removed the `BUFG → BUFGMUX → BUFGMUX` tree that failed Artix-7 Place 30-120.
- 4-stage sequential fabric trigger (levels, edges, pulse widths) and circular pre-trigger BRAM (`C_PRETRIG_BRAM`, default 16 RAMB36 / 64 KiB).
- Host OUT `CFG` / `ARM` / `QUERY` / `ABORT`, CLI wiring, and PulseView `.sr` trigger metadata.
- Wizard parameters `C_PRETRIG_BRAM` and `C_TRIG_STAGES`.
- Catalog `component.xml` packages only FT601 timing/impl XDCs. Board `PACKAGE_PIN` maps stay in the repo and are applied at the wrapper top level, avoiding Vivado 2025.2 `IP_Flow 19-395`, `Netlist 29-160`, and multi-board pin conflicts.
- Pre-trigger freeze math and sequential-trigger pulse compares are pipelined for 200 MHz.
- Sample dumps no longer trail status words. Status IN is QUERY-only. `ABORT` rearms cleanly for back-to-back captures.
- FT601 `ft_txe` is consumed from the registered `txe_r` sample, closing the 100 MHz input-to-`lock_idx_r` setup path without changing Lucid DATA-before-WR.
- Pack4 reset is registered for the 400 MHz / 2.5 ns sample domain.
- `ftplus_ft601_impl.xdc` uses plain `-quiet` `set_property` statements (no `foreach`).
- `examples/pt-alpha-catalog-ip/` batch-builds the catalog IP on `xc7a100tfgg484-2` with the shared Pt V2 LED map: 5.00 Hz LED0, lock/armed/triggered, version `1`. SRAM-only program helpers.
- PT_ALPHA catalog builds use global synthesis so the 36 FT601 `IOBUF` pads survive, and apply FT601 I/O delays in the top-level board XDC.
- Sequential-trigger `trig_hit` / `trig_index` are registered one cycle so the 200 MHz pulse-width compare no longer drives `trig_index` clock-enable.
- Capture prefills the requested pre-trigger depth, dumps an exact `window_words` count, and reports `trigger_index` as the buffer-relative sample offset. Host reads that exact size, skips the Jetson USB bus reset on open, and accepts per-stage `--stages-spec`.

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
