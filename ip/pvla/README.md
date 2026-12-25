# PVLA Vivado IP

Catalog IP for the internal FPGA logic analyzer.

**VLNV:** `greg676:user:pvla:1.0`

Educational **4 / 8 / 16-channel packer**: N samples fill one 32-bit USB word. First board is Alchitry Au V2 + Ft+ FT601. PHY is the Lucid DATA-before-WR core with **4 KiB write bursts**. Default pads are **IOBUF 245**: host OUT `CFG`/`ARM`/`QUERY`/`ABORT`, circular pre-trigger BRAM dump, status IN, stop-on-capture. Fabric holds a 1–4 stage hardware trigger. No DDR3.

## Add to a project

```
Settings → IP → Repository → <repo>/ip
```

Refresh the catalog. Drop **PVLA** on a Block Design.

FT601 pads are I/O of the IP so an IP-scoped XDC can bind package pins. They are not meant to be wired cell-to-cell on the canvas.

## Packing (32-bit USB word, `BE=0xF`)

| `C_NUM_CH` | Samples / word | Layout (oldest → newest) |
|---|---|---|
| 4 | 8 | `[3:0]=t+0` … `[31:28]=t+7` |
| **8** (default) | 4 | `[7:0]=t+0` … `[31:24]=t+3` |
| 16 | 2 | `[15:0]=t+0` … `[31:16]=t+1` |

RTL: `hdl/pvla_word_packer.v`. Capture instantiates **u_pack4, u_pack8, and u_pack16** and muxes by `C_NUM_CH`. Clocking Wizard (`hdl/pvla_clk_wiz.v`) from `ft_clk` makes **400 / 200 / 100 MHz**. `hdl/pvla_samp_clk.v` picks the matching BUFG output from wizard `C_NUM_CH` (7-series legal; no BUFGMUX cascade).

PHY, FIFO36, and pattern compare live in `hdl/` so the catalog IP is self-contained.

## Check (no Vivado)

```bash
python3 ip/pvla/scripts/tb_pvla_word_packer.py
python3 ip/pvla/scripts/check_pvla_ip.py
```

## Example BD

```bash
cd examples/alchitry-au-v2
vivado -mode batch -source tcl/pvla_bd_example.tcl
```

SRAM only. Do not program QSPI flash.
