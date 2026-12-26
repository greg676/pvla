# PVLA

Open-source **internal FPGA logic analyzer** IP. Drop one Vivado catalog block into a design instead of a Xilinx ILA, stream packed samples over an FT601 USB3 bridge, and keep the host design's USB/JTAG and DDR resources free.

**VLNV:** `greg676:user:pvla:1.0`

| Capture width | Advertised rate | USB payload |
|---|---|---|
| 4-bit | 400 MS/s | 50 Mword/s |
| 8-bit | 200 MS/s | 50 Mword/s |
| 16-bit | 100 MS/s | 50 Mword/s |

The Vivado IP Wizard selects width and rate. Default bring-up board is Alchitry Au V2 (`xc7a35tftg256-1`) + Ft+ FT601 (`0403:601f`). Buffering is BRAM only. This IP does not instantiate DDR3/MIG.

## Layout

| Path | Contents |
|---|---|
| [`ip/`](ip/) | Vivado IP Wizard, synthesizable RTL, Ft+ pin XDCs, Au V2 board files |
| [`sim/`](sim/) | Icarus testbenches and packer golden checks |
| [`host/`](host/) | MIT CLI / Python capture, loopback, PulseView `.sr` export, trigger applet |
| [`drivers/libsigrok-pvla-gpl/`](drivers/libsigrok-pvla-gpl/) | GPL-3 libsigrok / PulseView overlay (isolated from the MIT tree) |
| [`examples/alchitry-au-v2/`](examples/alchitry-au-v2/) | SRAM-loadable Au V2 capture top used on the bench |
| [`examples/pt-alpha-catalog-ip/`](examples/pt-alpha-catalog-ip/) | PT_ALPHA catalog-IP build (`xc7a100tfgg484-2`) with LED0 ID 2 blink pattern (2 quick blinks, 0.5 s off) |
| [`docs/`](docs/) | Architecture, wizard guide, [hardware triggers](docs/TRIGGERING.md), hardware safety, roadmap |

## Quick start

```bash
# Structural IP check (no Vivado)
python3 ip/pvla/scripts/check_pvla_ip.py
python3 ip/pvla/scripts/tb_pvla_word_packer.py

# RTL simulation
make -C sim/la test

# Host self-tests (no USB)
python3 host/ft601-capture/ft601_capture.py --self-test
```

Vivado: **Settings → IP → Repository → `<repo>/ip`**, refresh the catalog, drop **PVLA** on a Block Design. See [docs/VIVADO_IP_WIZARD.md](docs/VIVADO_IP_WIZARD.md).

Hardware: **SRAM / JTAG only. Never QSPI, never flash.** Read [docs/HARDWARE_SAFETY.md](docs/HARDWARE_SAFETY.md) before the first load. The PR #42 hard-trigger bitstream still needs Gregory's Verilog review before SRAM load.

## License

The IP, wizard, examples, simulation, and `host/` tools are **MIT** ([LICENSE](LICENSE)).

PulseView / libsigrok integration lives only under `drivers/libsigrok-pvla-gpl/` and is **GPL-3.0-or-later**, including the vendored Sipeed `sipeed-slogic-analyzer` sources. Do not copy those files into the MIT directories. See [drivers/libsigrok-pvla-gpl/README.md](drivers/libsigrok-pvla-gpl/README.md).

## Status

- Live bench baseline: 8 ch @ 200 MS/s packed counter into PulseView (source PR #38).
- Catalog IP: 4/8/16-bit packer, 400/200/100 MS/s wizard, Au V2 BD autoconnect (PRs #20, #31, #32, #44).
- Fabric 8-bit pattern lock + FT601 OUT ARM/QUERY (PR #42): simulation PASS, **not yet SRAM-loaded**.
- 4-stage hardware trigger and circular pre-trigger BRAM are in the catalog IP.
- Logic-analyzer parity items still open: browser GUI, MCP server. See [docs/ROADMAP.md](docs/ROADMAP.md).
