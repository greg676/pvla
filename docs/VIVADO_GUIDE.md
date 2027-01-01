# PVLA Vivado 2025.2 IP User Guide

This is the step-by-step guide to adding the PVLA logic analyzer IP (`greg676:user:pvla:1.0`, core revision 19) to a Vivado 2025.2 project. It covers the **Alchitry Pt V2** and the **Alchitry Au V2**, both with the **FT+** (FTDI FT601 USB3) bridge.

PVLA captures up to 16 internal FPGA signals and streams them to PulseView over the FT+. It uses block RAM only, so DDR3/MIG and the USB-JTAG cable stay free. From core revision 19 on, all ten FT601 pins sit in one collapsible **`FT601`** bus interface (`greg676:interface:ft601:1.0` / `ft601_rtl:1.0`, stored in `ip/interfaces/ft601/`). When that bus is made external, the generated wrapper has these ports:

```text
FT601_clk, FT601_data[31:0], FT601_be[3:0], FT601_rxf_n, FT601_txe_n,
FT601_oe_n, FT601_rd_n, FT601_wr_n, FT601_reset_n, FT601_wakeup_n
```

Every image in this guide is a real Vivado 2025.2 GUI screenshot, cropped but not edited otherwise.

## Contents

1. [Before you start](#1-before-you-start)
2. [Add the IP repository and board files](#2-add-the-ip-repository-and-board-files)
3. [Create a project (Pt V2 or Au V2)](#3-create-a-project-pt-v2-or-au-v2)
4. [Create a block design and add PVLA](#4-create-a-block-design-and-add-pvla)
5. [Customization wizard: every parameter](#5-customization-wizard-every-parameter)
6. [Connect probes, clock and reset](#6-connect-probes-clock-and-reset)
7. [The FT601 bus: Make External and the HDL wrapper](#7-the-ft601-bus-make-external-and-the-hdl-wrapper)
8. [Status LEDs](#8-status-leds)
9. [Constraints (XDC) with the FT601_* port names](#9-constraints-xdc-with-the-ft601_-port-names)
10. [RTL-only flow (no block design)](#10-rtl-only-flow-no-block-design)
11. [Synthesis, implementation and timing checks](#11-synthesis-implementation-and-timing-checks)
12. [Load the bitstream (SRAM only)](#12-load-the-bitstream-sram-only)
13. [Upgrade an existing project from the pre-bus IP](#13-upgrade-an-existing-project-from-the-pre-bus-ip)
14. [Troubleshooting](#14-troubleshooting)
15. [Verified Tcl scripts](#15-verified-tcl-scripts)

---

## 1. Before you start

| Item | Value |
|---|---|
| Tool | Vivado 2025.2 (the screenshots and builds in this guide use SW Build 6299465) |
| IP | `greg676:user:pvla:1.0`, core revision 19 |
| Pt V2, first batch (`PT_ALPHA`) | `xc7a100tfgg484-2`, `C_BOARD = 0`, `ft_data[0] = AB13` |
| Pt V2, production (`PT_V2`) | `xc7a100tfgg484-2`, `C_BOARD = 1`, `ft_data[0] = R14` |
| Au V2 (`AU_V2`, IP default) | `xc7a35tftg256-1` in the repo board file (Alchitry Labs lists `-2`), `C_BOARD = 2`, `ft_data[0] = T8` |
| Modes | 4-bit @ 400 MS/s, 8-bit @ 200 MS/s, 16-bit @ 100 MS/s (switchable at runtime from PulseView) |

Get the sources:

```bash
git clone https://github.com/greg676/pvla.git
cd pvla
```

Hardware notes:

- The FT+ uses the Pt V2 **Bank A** connector, so Bank A must be cleared of any other use while PVLA is in the design. See the [reserved pin map](PINOUT.md).
- Every PVLA design should blink an onboard LED. Section 8 gives the LED rules.

---

## 2. Add the IP repository and board files

The catalog IP is in `ip/pvla/`, the FT601 bus definition is in `ip/interfaces/ft601/`, and the Au V2 board files are in `ip/boards/`. Adding the parent folder `ip/` picks up both the IP and the bus definition.

**GUI:**

1. Open **Tools → Settings**, then **IP → Repository**.
2. Click **+** (**Add Repository**) and choose `<repo>/ip`. Vivado reports the IP it found (`greg676:user:pvla:1.0`).
3. Click **OK**.

Do not point the repository at the git root or at `ip/pvla` alone.

**Tcl** (works in the Tcl Console and in batch mode):

```tcl
set repo_root /path/to/pvla
set_property ip_repo_paths [list $repo_root/ip] [current_project]
update_ip_catalog -rebuild
get_ipdefs greg676:user:pvla:1.0
```

**Board files (optional, Au V2):** the Au V2 board part `greg676:alchitry_au_v2:part0:1.0` lives in `ip/boards`. Add it in Tcl:

```tcl
set_property board_part_repo_paths [list $repo_root/ip/boards] [current_project]
get_board_parts greg676:*
```

With the board part set, the IP's block-design hook names the clock and reset ports `sys_clock` and `reset`. With a part only, they are `clk` and `rst_n`.

![Vivado IP Catalog showing PVLA greg676:user:pvla:1.0 from the user repository ip/](images/vivado-guide/01-ip-catalog.png)

*Screenshot: IP Catalog, search "pvla", showing `greg676:user:pvla:1.0` under User Repository `<repo>/ip`.*

---

## 3. Create a project (Pt V2 or Au V2)

**GUI:** choose **File → Project → New**, pick **RTL Project**, and select the part:

| Board | Part to select |
|---|---|
| Alchitry Pt V2 (first batch or production) | `xc7a100tfgg484-2` |
| Alchitry Au V2 | `xc7a35tftg256-1`, or **Boards → Alchitry Au V2** if you added `ip/boards` |

**Tcl:**

```tcl
# Pt V2
create_project pvla_user_pt ./pvla_user_pt -part xc7a100tfgg484-2

# Au V2 (part only)
create_project pvla_user_au ./pvla_user_au -part xc7a35tftg256-1
```

For the Au V2 with the board part, create the project as above, then:

```tcl
set_property board_part_repo_paths [list $repo_root/ip/boards] [current_project]
set_property board_part greg676:alchitry_au_v2:part0:1.0 [current_project]
```

Then add the IP repository as in section 2.

---

## 4. Create a block design and add PVLA

1. In Flow Navigator, click **IP Integrator → Create Block Design**. Keep the default name or choose your own (the examples use `pvla_bd`).
2. In the diagram, click **+** (**Add IP**), search for **PVLA**, and double-click it.
3. The IP's block-design hook runs automatically. It creates the clock and reset ports (`clk`/`rst_n`, or `sys_clock`/`reset` with a board part) and promotes the `FT601` bus to one external interface port `/FT601`. You do not need Connection Automation.

Tcl equivalent:

```tcl
create_bd_design pvla_bd
create_bd_cell -type ip -vlnv greg676:user:pvla:1.0 pvla_0
```

Double-click `pvla_0` to open the customization wizard (next section).

---

## 5. Customization wizard: every parameter

The wizard has one page, **General**, with the groups **Capture**, **Clocks vs FT601 100 MHz**, **PHY and board** and **AXI4-Lite**.

![PVLA customization wizard, Capture group](images/vivado-guide/02-wizard-capture.png)

*Screenshot: Re-customize IP for `pvla_0` in the counter demo. The symbol preview on the left shows the collapsed `FT601` bus.*

![PVLA customization wizard, pre-trigger and trigger stages](images/vivado-guide/03-wizard-trigger-pretrig.png)

*Screenshot: built-in test source, pre-trigger BRAM, derived pre-trigger samples, trigger stages and default post-trigger samples.*

![PVLA customization wizard, clocks and PHY](images/vivado-guide/04-wizard-clocks-phy.png)

*Screenshot: advertised sample rate, sample divider and PHY. This demo instance has width 16 but still shows 200 MS/s selected, because the demo script set `C_SAMPLE_MHZ` explicitly. The rate follows the width when you change the width in the wizard.*

![PVLA customization wizard, board, pads and AXI](images/vivado-guide/05-wizard-board-axi.png)

*Screenshot: Ft+ board pinout, DATA pads, optional Br Bank A probe XDC and AXI4-Lite slave.*

| Parameter | Wizard label | Values | Default | What it does |
|---|---|---|---|---|
| `C_NUM_CH` | Default width (host-switchable 4/8/16) | 4, 8, 16 | 8 | Power-on capture width. `probe_i[15:0]` is always 16 bits; PulseView switches 4/8/16 at runtime. |
| `C_INPUT_PATH` | Input path | 0 = Built-in Test Counter / Selectable, 1 = BD Fabric Probes (`probe_i[15:0]`) | 1 | Use 1 to scope your own signals on `probe_i`. |
| `C_DEFAULT_SOURCE` | Built-in test source | 0 = Counter, 1 = Walking-one, 2 = BD probe_i | 0 | Only used when Input path = 0. |
| `C_PRETRIG_BRAM` | Pre-trigger BRAM (RAMB36) | 4–40 | 16 (64 KiB) | Circular pre-trigger buffer size. |
| `C_PRETRIG_SAMPLES` | Pre-trigger samples (derived) | derived | 65536 | `C_PRETRIG_BRAM * 1024 * (32 / C_NUM_CH)`. Read-only result. |
| `C_TRIG_STAGES` | Hardware trigger stages | 1–4 | 4 | Sequential trigger stages (levels, edges, pulse widths). |
| `C_DEFAULT_POST` | Default post-trigger samples | integer | 2048 | Post-trigger sample count at power-on. |
| `C_SAMPLE_CLK_SRC` | Sample clock | 0 = Clocking Wizard from ft_clk, 1 = External sample_clk | 0 | Leave at 0 for normal FT+ use. |
| `C_SAMPLE_MHZ` | Advertised sample rate | 100, 200, 400 | 200 | Follows `C_NUM_CH`: 400 / 200 / 100 MS/s for 4 / 8 / 16 channels. |
| `C_SAMPLE_DIV` | Sample divider | 1, 2, 4, 8 | 1 | Extra divider. 1 keeps 50 Mword/s on USB. |
| `C_PHY` | PHY | 0 = FT601, 1 = STREAM | 0 | FT601 drives the FT+ pads. STREAM exposes `m_axis_*` instead. |
| `C_BOARD` | Ft+ board pinout | 0 = PT_ALPHA, 1 = PT_V2, 2 = AU_V2 | 2 | Selects the FT+ pin map for your board. |
| `C_PAD_MODE` | DATA pads | 0 = IOBUF 245, 1 = ALWAYS_DRIVE | 0 | Keep 0. IOBUF pads are needed for host OUT commands. |
| `C_INCLUDE_BR_XDC` | Include Br Bank A probe XDC | 0 = No (user-wired), 1 = Yes (Br Bank A) | 0 | Optional, Pt only. Leave 0 when you wire `probe_i` yourself. |
| `C_HAS_AXI` | AXI4-Lite slave | 0 = Disabled, 1 = Enabled | 0 | Optional control port. Leave 0; PulseView controls PVLA over FT601. |

Recommended settings for scoping your own design:

```tcl
set_property -dict [list \
    CONFIG.C_BOARD        {0} \
    CONFIG.C_NUM_CH       {16} \
    CONFIG.C_INPUT_PATH   {1} \
    CONFIG.C_PRETRIG_BRAM {16} \
    CONFIG.C_TRIG_STAGES  {4} \
] [get_bd_cells pvla_0]
```

Use `CONFIG.C_BOARD {1}` for a production Pt V2 and `{2}` for an Au V2. Setting `C_NUM_CH` also updates `C_SAMPLE_MHZ` and the derived `C_PRETRIG_SAMPLES`. In the verified Pt V2 run, `C_NUM_CH = 16` gave `C_SAMPLE_MHZ = 100` and `C_PRETRIG_SAMPLES = 32768`.

---

## 6. Connect probes, clock and reset

**Probes.** `probe_i[15:0]` takes the internal signals you want to see. Bit `n` is channel `Dn` in PulseView. In the counter demo, a 16-bit counter (`demo_signal_counter`) drives it. To use your own logic:

1. Add your RTL to the project (**Add Sources → Add or create design sources**).
2. In the block design, right-click → **Add Module...** and pick your module.
3. Connect your 16-bit signal bus to `pvla_0/probe_i`. If your bus is narrower, concatenate it and tie the unused upper bits to 0.

```tcl
add_files -norecurse [list \
    $repo_root/examples/pt-alpha-bd-counter-demo/rtl/demo_signal_counter.v \
    $repo_root/examples/pt-alpha-bd-counter-demo/rtl/pvla_led_id2.v]
update_compile_order -fileset sources_1
create_bd_cell -type module -reference demo_signal_counter demo_signal_counter_0
connect_bd_net [get_bd_pins demo_signal_counter_0/sig_out] [get_bd_pins pvla_0/probe_i]
```

**Clock and reset.** `clk` is the 100 MHz board oscillator (Pt V2 `W19`, Au V2 `N14`). `rst_n` is the active-low board reset (Pt V2 `N15`, Au V2 `P6`). The hook already connects `pvla_0/clk` and `pvla_0/rst_n` to these ports. Connect your own modules to the same ports:

```tcl
connect_bd_net [get_bd_ports clk]   [get_bd_pins demo_signal_counter_0/clk]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins demo_signal_counter_0/rst_n]
```

The sample clocks (400/200/100 MHz) are generated inside PVLA from `FT601_clk` by a Clocking Wizard, so you do not supply them.

**Status outputs.** `status_o[7:0]` and `mmcm_locked_o` feed the LEDs (section 8). `status_o[0]` is *armed* and `status_o[1]` is *triggered*.

---

## 7. The FT601 bus: Make External and the HDL wrapper

When PVLA is added, the hook already makes `FT601` external. If you deleted that connection, or you are upgrading an older design:

1. Click the `FT601` interface pin on `pvla_0` (the pin with the **+** marker).
2. Right-click → **Make External** (Ctrl+T).
3. If Vivado names the new port something else, rename it to `FT601` so the wrapper ports get the `FT601_*` names used by the XDC.

![Right-click menu on pvla_0/FT601 showing Make External](images/vivado-guide/07-make-external.png)

*Screenshot: the `FT601` pin of `pvla_0` was disconnected for this capture so the **Make External** command appears in the menu. The external `FT601` port is still on the canvas.*

Tcl:

```tcl
if {[get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins pvla_0/FT601]] eq ""} {
    make_bd_intf_pins_external -name FT601 [get_bd_intf_pins pvla_0/FT601]
}
```

Then validate and save:

```tcl
validate_bd_design
save_bd_design
```

![Block design pvla_bd with the single external FT601 bus port](images/vivado-guide/06-bd-ft601-collapsed.png)

*Screenshot: the counter demo block design. `pvla_0` shows one collapsed `FT601` bus pin connected to the single external `FT601` port; `probe_i[15:0]` comes from `demo_signal_counter_0`, and `pvla_led_id2_0` drives `led[7:0]`.*

**Global synthesis.** Before generating output products, set the block design to global synthesis. Out-of-context synthesis cannot keep the FT601 tristate pads, and turns the DATA/BE pins into output-only OBUFs:

```tcl
set_property synth_checkpoint_mode None [get_files pvla_bd.bd]
generate_target all [get_files pvla_bd.bd]
```

**HDL wrapper.** In the Sources window, right-click the block design → **Create HDL Wrapper...** → **Let Vivado manage wrapper and auto-update**. Then make sure the wrapper is the top (right-click → **Set as Top**).

```tcl
make_wrapper -files [get_files pvla_bd.bd] -top
add_files -norecurse [get_files pvla_bd_wrapper.v]
set_property top pvla_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1
```

The wrapper ports are `FT601_clk`, `FT601_data[31:0]`, `FT601_be[3:0]`, `FT601_rxf_n`, `FT601_txe_n`, `FT601_oe_n`, `FT601_rd_n`, `FT601_wr_n`, `FT601_reset_n`, `FT601_wakeup_n`, plus `clk`, `rst_n` and `led[7:0]` (or `sys_clock`/`reset` with the Au V2 board part).

---

## 8. Status LEDs

Every PVLA design drives the onboard LEDs with this pattern:

| LED | Pt V2 pin | Au V2 pin | Meaning |
|---|---|---|---|
| `led[0]` | `P19` | `K13` | Blink ID 2: 100 ms on, 100 ms off, 100 ms on, 500 ms off (800 ms cycle) |
| `led[1]` | `P20` | `K12` | MMCM lock (`mmcm_locked_o`) |
| `led[2]` | `T21` | `L14` | Armed (`status_o[0]`) |
| `led[3]` | `R19` | `L13` | Triggered (`status_o[1]`) |
| `led[4..7]` | `V22, U21, T20, W20` | `M15, M14, M12, P14` | Version `4'b0001` (LSB on `led[4]`) |

The ready-made block is [examples/pt-alpha-bd-counter-demo/rtl/pvla_led_id2.v](../examples/pt-alpha-bd-counter-demo/rtl/pvla_led_id2.v). Add it to the project (done in section 6), then in the block design use **Add Module... → pvla_led_id2**:

```tcl
create_bd_cell -type module -reference pvla_led_id2 pvla_led_id2_0
connect_bd_net [get_bd_ports clk]   [get_bd_pins pvla_led_id2_0/clk]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins pvla_led_id2_0/rst_n]
connect_bd_net [get_bd_pins pvla_0/mmcm_locked_o] [get_bd_pins pvla_led_id2_0/mmcm_locked]
connect_bd_net [get_bd_pins pvla_0/status_o]      [get_bd_pins pvla_led_id2_0/status]
create_bd_port -dir O -from 7 -to 0 led
connect_bd_net [get_bd_pins pvla_led_id2_0/led] [get_bd_ports led]
```

The LEDs are optional pins, but without them you lose the visual check that the right design is loaded.

---

## 9. Constraints (XDC) with the FT601_* port names

The catalog IP packages only FT601 timing and implementation helpers, not board pin maps. Add a top-level XDC that matches your wrapper port names.

| Flow | Port names | Constraint file |
|---|---|---|
| Block design, Pt V2 first batch (`PT_ALPHA`) | `FT601_*` | [examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc](../examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc) |
| RTL top, Pt V2 first batch | `ft_*` | [examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc](../examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc) |
| RTL top, Au V2 | `ft_*` | [examples/alchitry-au-v2/constraints/au_v2_board.xdc](../examples/alchitry-au-v2/constraints/au_v2_board.xdc) |
| Production Pt V2 pin map (reference) | `ft_*` | [ip/pvla/xdc/ftplus_ft601_pt_v2.xdc](../ip/pvla/xdc/ftplus_ft601_pt_v2.xdc) |

```tcl
add_files -fileset constrs_1 $repo_root/examples/pt-alpha-bd-counter-demo/constraints/pt_alpha_board.xdc
```

For a **block design on the Au V2 or production Pt V2**, copy the matching RTL XDC and rename the FT601 ports:

| RTL / IP port | Block-design wrapper port |
|---|---|
| `ft_clk` | `FT601_clk` |
| `ft_data[31:0]` | `FT601_data[31:0]` |
| `ft_be[3:0]` | `FT601_be[3:0]` |
| `ft_rxf` | `FT601_rxf_n` |
| `ft_txe` | `FT601_txe_n` |
| `ft_oe` | `FT601_oe_n` |
| `ft_rd` | `FT601_rd_n` |
| `ft_wr` | `FT601_wr_n` |
| `ft_reset` | `FT601_reset_n` |
| `ft_wakeup` | `FT601_wakeup_n` |

If you used the Au V2 board part, also rename `clk` → `sys_clock` and `rst_n` → `reset` in the XDC. The clock *name* `ft_clk` created by `create_clock ... [get_ports FT601_clk]` stays as it is.

For a **production Pt V2** block design, start from the `PT_ALPHA` block-design XDC and change only `FT601_data[0:13]`:

| Port | PT_ALPHA | PT_V2 |
|---|---|---|
| `FT601_data[0]` | AB13 | R14 |
| `FT601_data[1]` | AA13 | P14 |
| `FT601_data[2]` | AA11 | R16 |
| `FT601_data[3]` | AA10 | P15 |
| `FT601_data[4]` | AB12 | R17 |
| `FT601_data[5]` | AB11 | P16 |
| `FT601_data[6]` | Y14 | P17 |
| `FT601_data[7]` | W14 | N17 |
| `FT601_data[8]` | AB15 | W17 |
| `FT601_data[9]` | AA15 | V17 |
| `FT601_data[10]` | W16 | T18 |
| `FT601_data[11]` | W15 | R18 |
| `FT601_data[12]` | AB17 | AB20 |
| `FT601_data[13]` | AB16 | AA19 |

All other FT601, clock, reset and LED pins are the same on both Pt V2 versions. Check the log for `No ports matched` warnings (Vivado 12-584): each one means an XDC line names a port that does not exist, so that constraint was skipped.

---

## 10. RTL-only flow (no block design)

In an RTL project you create PVLA as an IP instance and instantiate it from your own top. The bus interface only affects block designs, so the RTL ports keep their `ft_*` names.

1. Add the IP repository (section 2).
2. Open **IP Catalog → PVLA → Customize IP**, set the parameters, and keep the module name `pvla_0`. Then set global synthesis as shown below.
3. Write a top module that instantiates `pvla_0` and drives the LEDs.
4. Add the RTL board XDC (with `ft_*` names).

```tcl
create_ip -vlnv greg676:user:pvla:1.0 -module_name pvla_0
set_property -dict [list \
    CONFIG.C_BOARD {0} \
    CONFIG.C_NUM_CH {8} \
    CONFIG.C_PRETRIG_BRAM {16} \
    CONFIG.C_TRIG_STAGES {4} \
    CONFIG.C_INPUT_PATH {0} \
] [get_ips pvla_0]
generate_target all [get_ips pvla_0]
set_property generate_synth_checkpoint false [get_files pvla_0.xci]
```

Instantiation (from [examples/pt-alpha-catalog-ip/rtl/pvla_pt_alpha_top.v](../examples/pt-alpha-catalog-ip/rtl/pvla_pt_alpha_top.v)):

```verilog
pvla_0 u_pvla (
    .clk            (clk),
    .rst_n          (rst_n),
    .probe_i        (probe_i),      // your 16 internal signals
    .status_o       (status),
    .mmcm_locked_o  (mmcm_locked),
    .ft_clk         (ft_clk),
    .ft_data        (ft_data),
    .ft_be          (ft_be),
    .ft_rxf         (ft_rxf),
    .ft_txe         (ft_txe),
    .ft_oe          (ft_oe),
    .ft_rd          (ft_rd),
    .ft_wr          (ft_wr),
    .ft_reset       (ft_reset),
    .ft_wakeup      (ft_wakeup)
);
```

Complete RTL examples:

- Pt V2 first batch: [examples/pt-alpha-catalog-ip/](../examples/pt-alpha-catalog-ip/) (`tcl/build_pt_alpha_catalog.tcl`)
- Au V2: [examples/alchitry-au-v2/](../examples/alchitry-au-v2/) (`tcl/build_au_v2_catalog.tcl`, top `pvla_au_v2_top.v`)

---

## 11. Synthesis, implementation and timing checks

**GUI:** click **Generate Bitstream**, which runs synthesis and implementation first. For better timing margin, use the implementation settings from the examples: **Settings → Implementation**, `place_design` directive `ExtraTimingOpt`, `route_design` directive `AggressiveExplore`, and `phys_opt_design` enabled after routing.

**Tcl:**

```tcl
set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE ExtraTimingOpt [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "WNS [get_property STATS.WNS [get_runs impl_1]] WHS [get_property STATS.WHS [get_runs impl_1]]"
open_run impl_1
puts "IOBUF [llength [get_cells -hier -quiet -filter {REF_NAME == IOBUF}]]"
report_timing_summary -file timing_summary.rpt
```

Check:

- **WNS ≥ 0** and **WHS ≥ 0** in the Design Timing Summary.
- **IOBUF count = 36** (32 `FT601_data` + 4 `FT601_be`). Fewer means the pads were synthesized as outputs.
- No `[Place 30-120]` placement errors in the implementation log.
- No `No ports matched` constraint warnings.

![Implemented Design Timing Summary for the counter demo](images/vivado-guide/08-timing-summary.png)

*Screenshot: implemented counter demo on `xc7a100tfgg484-2`, WNS 0.173 ns, WHS 0.050 ns, 0 failing endpoints.*

---

## 12. Load the bitstream (SRAM only)

Load to FPGA SRAM over JTAG. **Never write flash**: no `--write-flash`, no `.mcs`, no `write_cfgmem`. A power cycle restores the board's own image.

```bash
# Pt V2
openFPGALoader --fpga-part xc7a100tfgg484 --write-sram pvla_bd_wrapper.bit

# Au V2
openFPGALoader -b alchitry_au --write-sram pvla_bd_wrapper.bit
```

The Pt V2 is shared between projects, so check that nobody else is using it before loading. After loading, `led[0]` should show the ID 2 blink and `led[1]` should be on (MMCM locked). Then open PulseView as described in the [Application Manual](manuals/APPLICATION_MANUAL.md).

---

## 13. Upgrade an existing project from the pre-bus IP

Projects built with core revision 18 or earlier have ten loose `ft_*` block-design ports. To move to the single `FT601` bus:

1. Pull the new sources (`git pull`) so `ip/pvla` and `ip/interfaces/ft601` are up to date.
2. Open the project and refresh the catalog:

```tcl
update_ip_catalog -rebuild
report_ip_status
upgrade_ip [get_ips *pvla*]
```

   In the GUI: **Reports → Report IP Status → Upgrade Selected**.

3. Open the block design. After `upgrade_ip`, Vivado has already added an external `/FT601` bus and shows its `FT601_*` ports, but that auto-created port has no port maps, so its `FT601_*` ports disappear from the saved design and from the wrapper. The ten old loose ports `ft_clk`, `ft_data`, `ft_be`, `ft_rxf`, `ft_txe`, `ft_oe`, `ft_rd`, `ft_wr`, `ft_reset` and `ft_wakeup` are also still there. Before deleting them, check whether any of your own logic shares a net with one of them. The old counter demo, for example, clocked `demo_signal_counter_0` from `ft_clk`. Disconnect that logic first, then delete the old ports, and reconnect the logic, for example to `clk`. If you reconnect it while it is still on the old `ft_clk` net, `pvla_0/ft_clk` gets pulled onto the board clock.

```tcl
open_bd_design [get_files pvla_bd.bd]
# Old counter demo only: its counter was clocked from ft_clk.
disconnect_bd_net [get_bd_nets -of_objects [get_bd_pins demo_signal_counter_0/clk]] [get_bd_pins demo_signal_counter_0/clk]
foreach p {ft_clk ft_data ft_be ft_rxf ft_txe ft_oe ft_rd ft_wr ft_reset ft_wakeup} {
    set port [get_bd_ports -quiet $p]
    if {$port ne ""} { delete_bd_objs $port }
}
connect_bd_net [get_bd_ports clk] [get_bd_pins demo_signal_counter_0/clk]
```

4. Delete the auto-created `/FT601` port, the leftover interface net and the leftover scalar nets on the `pvla_0` `ft_*` pins, then make the bus external again as `FT601`. In the GUI, delete the `/FT601` port, then right-click `pvla_0/FT601` and choose **Make External**.

```tcl
if {[get_bd_intf_ports -quiet /FT601] ne ""} { delete_bd_objs [get_bd_intf_ports /FT601] }
foreach n [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins pvla_0/FT601]] { delete_bd_objs $n }
foreach p {ft_clk ft_data ft_be ft_rxf ft_txe ft_oe ft_rd ft_wr ft_reset ft_wakeup} {
    set n [get_bd_nets -quiet -of_objects [get_bd_pins -quiet pvla_0/$p]]
    if {$n ne "" && [llength [get_bd_pins -quiet -of_objects $n]] <= 1 && [get_bd_ports -quiet -of_objects $n] eq ""} {
        delete_bd_objs $n
    }
}
make_bd_intf_pins_external -name FT601 [get_bd_intf_pins pvla_0/FT601]
validate_bd_design
save_bd_design
```

   After this, `get_bd_ports` lists `FT601_clk`, `FT601_data`, `FT601_be`, `FT601_rxf_n`, `FT601_txe_n`, `FT601_oe_n`, `FT601_rd_n`, `FT601_wr_n`, `FT601_reset_n` and `FT601_wakeup_n`, and they are still there after the design is closed and reopened. If `validate_bd_design` reports `pvla_0/ft_clk`, `pvla_0/ft_rxf` or `pvla_0/ft_txe` as unconnected, a leftover net is still blocking the bus connection; repeat this step.

5. Regenerate the wrapper (right-click the block design → **Create HDL Wrapper...**, or `make_wrapper -files [get_files pvla_bd.bd] -top`).
6. Update the XDC: rename every `ft_*` port to its `FT601_*` name (table in section 9), including inside the SLEW, DRIVE and input/output delay lines. Keep the clock name `ft_clk`.
7. Rebuild and check WNS/WHS, 36 IOBUFs and the constraint log.

RTL-only projects do not need steps 3–6, because their top-level ports are still `ft_*`.

---

## 14. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| PVLA is not in the IP Catalog | The repository path is wrong. Add `<repo>/ip`, then `update_ip_catalog -rebuild`. |
| `open_bd_design` fails with `[BD 41-115] Interface port FT601 already has a connection` | Block designs saved with the first FT601-bus version (PR #15) could not be reopened, because the IP hook reconnected `FT601` while the design was loading. This is fixed in `ip/pvla/bd/bd.tcl` by this guide's change. |
| Banner "block in this design should be upgraded", or critical warning `[BD 41-1178]` | Run **Report IP Status → Upgrade Selected**, or `upgrade_ip [get_ips *pvla*]`. |
| Critical warning `[BD 41-967] AXI interface pin /pvla_0/s_axi is not associated to any clock` | Harmless when `C_HAS_AXI = 0`; the AXI port is disabled. |
| `No ports matched 'ft_...'` (Vivado 12-584) | The XDC still uses old `ft_*` port names on a block-design wrapper. Rename them to `FT601_*` (section 9). |
| Fewer than 36 IOBUFs, FT601 data errors | The block design or IP was synthesized out of context. Set `synth_checkpoint_mode None` on the BD, or `generate_synth_checkpoint false` on `pvla_0.xci`, and rebuild. |
| `[Place 30-120]` or negative WNS | Check that the XDC matches the board (`C_BOARD`), use the implementation directives in section 11, and check the clock constraints on `clk` and `FT601_clk`. |
| Wrapper ports are `sys_clock`/`reset` instead of `clk`/`rst_n` | A board part is set. Rename the ports in the XDC or clear the board part. |
| PulseView sees no device | Check the FT+ cable and that `lsusb` shows `0403:601f`. See the [Application Manual](manuals/APPLICATION_MANUAL.md). Check the LED pattern first. |
| `led[0]` blinks a different pattern | Another design is loaded. Reload the PVLA bitstream to SRAM. |

---

## 15. Verified Tcl scripts

The Tcl in this guide was run in Vivado 2025.2 batch mode on `xc7a100tfgg484-2` unless noted:

| Flow | Result |
|---|---|
| Pt V2 block-design flow (sections 2–9 and 11), including closing and reopening the saved block design, global synthesis, wrapper generation and bitstream | Bitstream complete, WNS +0.173 ns, WHS +0.050 ns, 36 IOBUFs, no `Place 30-120`, no `No ports matched` |
| Au V2 block-design flow with the board part `greg676:alchitry_au_v2:part0:1.0` (`xc7a35tftg256-1`) | Wrapper generated with `FT601_*`, `probe_i`, `sys_clock` and `reset`; saved block design reopened cleanly (not implemented) |
| RTL-only flow (section 10), Pt V2 catalog example | Bitstream complete, WNS +0.178 ns, WHS +0.056 ns, 36 IOBUFs |
| Upgrade flow (section 13), starting from the counter demo built with core revision 18 | Bitstream complete, WNS +0.173 ns, WHS +0.050 ns, 36 IOBUFs, wrapper ports `FT601_*` |

Ready-made full builds: [examples/pt-alpha-bd-counter-demo/tcl/build_demo.tcl](../examples/pt-alpha-bd-counter-demo/tcl/build_demo.tcl), [examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl](../examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl), [examples/alchitry-au-v2/tcl/build_au_v2_catalog.tcl](../examples/alchitry-au-v2/tcl/build_au_v2_catalog.tcl).

See also: [Vivado IP Wizard parameter page](VIVADO_IP_WIZARD.md), [Firmware Manual](manuals/FIRMWARE_MANUAL.md), [Hardware Manual](manuals/HARDWARE_MANUAL.md), [Pin map](PINOUT.md), [Triggering](TRIGGERING.md).
