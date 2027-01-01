# Vivado IP Wizard

For the full step-by-step walkthrough with screenshots, see the [Vivado IP User Guide](VIVADO_GUIDE.md).

## Add the catalog

1. Open the user design in Vivado.
2. **Settings → IP → Repository** and add `<repo>/ip` (the directory that contains `pvla/component.xml`).
3. Refresh the IP catalog and search for **PVLA** (`greg676:user:pvla:1.0`).

Do not point the repository at the git root or at `ip/pvla`.

## Customize IP

| Parameter | Default | Meaning |
|---|---|---|
| `C_NUM_CH` | 8 | 4 / 8 / 16 packing mode; resizes `probe_i` |
| `C_SAMPLE_MHZ` | 200 | Tracks width: 400 / 200 / 100 for 4 / 8 / 16 |
| `C_SAMPLE_DIV` | 1 | Extra 1/2/4/8 divider; default keeps 50 Mword/s USB |
| `C_SAMPLE_CLK_SRC` | Clocking Wizard | 400/200/100 MHz from `ft_clk`, or external `sample_clk`. Width picks the buffered MMCM clock; no BUFGMUX. |
| `C_INPUT_PATH` | Internal | Fabric probes or external LVCMOS33 pins |
| `C_DEFAULT_SOURCE` | Counter | Counter / walking-one / BD `probe_i` |
| `C_PRETRIG_BRAM` | 16 | Circular pre-trigger RAMB36 count, 4–40 (default 64 KiB) |
| `C_PRETRIG_SAMPLES` | derived | `C_PRETRIG_BRAM * 1024 * (32/C_NUM_CH)` |
| `C_TRIG_STAGES` | 4 | Sequential hardware trigger stages, 1–4 |
| `C_DEFAULT_POST` | 2048 | Default post-trigger samples |
| `C_PAD_MODE` | IOBUF 245 | Bidirectional 245 pads (needed for host OUT) |
| `C_PHY` | FT601 | STREAM exposes `m_axis_*` instead of FT601 pads |
| `C_BOARD` | AU_V2 | Ft+ pinout: AU_V2 / PT_V2 / PT_ALPHA |
| `C_HAS_AXI` | Off | Optional AXI4-Lite slave; default off |
| `C_INCLUDE_BR_XDC` | Off | Optional Br Bank A probe pins |

Safe advertised set: **4-bit @ 400 MS/s, 8-bit @ 200 MS/s, 16-bit @ 100 MS/s**. Do not advertise 800/400/200.

On Artix-7 speed grade -1, 400 MHz fabric clocks are in BUFG spec; HR IOB LVCMOS33 is not. FT601 DATA stays 100 MHz. If 4-bit timing misses, raise `C_SAMPLE_DIV` or stay on 8-bit.

## Block Design

Drop PVLA on the canvas. All 10 `ft_*` pins (including `ft_clk`) are grouped into a single collapsible **`FT601`** bus interface (`greg676:interface:ft601:1.0` / `ft601_rtl:1.0`, stored in `ip/interfaces/ft601/`). `bd/bd.tcl` wires clock/reset and promotes `pvla_0/FT601` to a single external `/FT601` interface port (generating top-level wrapper ports `FT601_clk`, `FT601_data[31:0]`, `FT601_be[3:0]`, `FT601_rxf_n`, `FT601_txe_n`, `FT601_oe_n`, `FT601_rd_n`, `FT601_wr_n`, `FT601_reset_n`, `FT601_wakeup_n`). It does not call `apply_bd_automation`.

**Upgrading an existing Block Design (core revision <= 18 -> 19):** run `update_ip_catalog -rebuild` and `upgrade_ip [get_ips *pvla*]` (or Reports -> Report IP Status -> Upgrade Selected), delete the old loose `ft_*` BD ports, make `pvla_0/FT601` external as `FT601` (`make_bd_intf_pins_external -name FT601 [get_bd_intf_pins pvla_0/FT601]`), regenerate the HDL wrapper, and update your XDC port names to `FT601_*`.

- Board part `greg676:alchitry_au_v2:part0:1.0` (board repo `<repo>/ip/boards`): wrapper ports `/sys_clock` and `/reset`.
- Part only: `/clk` and `/rst_n`.
- AXI-lite, when enabled, shares the sys clock. The IP does not invent an AXI master.

Example:

```bash
cd examples/alchitry-au-v2
vivado -mode batch -source tcl/pvla_bd_example.tcl
```

Optional before sourcing: `set pvla_num_ch 4` (or 8 / 16).

## Repackage

```tcl
source ip/pvla/pvla_vivado_ip.tcl
```

Cloud CI cannot run Vivado. Catalog GUI, Connection Automation, and bitstream generation need a Vivado machine.

## Checks without Vivado

```bash
python3 ip/pvla/scripts/check_pvla_ip.py
python3 ip/pvla/scripts/tb_pvla_word_packer.py
# tb_pvla_samp_clk.v runs from check_pvla_ip.py and make -C sim/la test
xmllint --noout ip/pvla/component.xml
```

`component.xml` keeps per-board XDC enablement (`C_BOARD` / `C_INCLUDE_BR_XDC`) and `scopedToRef pvla`. `check_pvla_ip.py` fails if a board pin XDC is missing that enablement.

PT_ALPHA catalog-IP bitstream on `xc7a100tfgg484-2`:

```bash
vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl
```
