# PVLA in Alchitry Labs 2 (Lucid V2) — Alchitry Pt V2 Tutorial

Drop the **PVLA** logic analyzer directly into your own **Lucid V2** design in **Alchitry Labs 2** on the **Alchitry Pt V2 100T** (`xc7a100tfgg484-2`), wire up to 16 internal FPGA signals to `probe_i`, and scope them live in **PulseView** (`pulseview-pvla`) over the **Ft+ (FT601 USB3)** element.

No external jumper wires, no DDR3/MIG, and no USB-JTAG conflict — PVLA buffers strictly in Artix-7 BRAM (16 RAMB36 = 64 KiB pre-trigger buffer) and streams over the Ft+ USB3 bridge.

---

> ### Bank A vs. Bank B Connector Rule
> - **Bank A is reserved for the Ft+ (FT601) element.** Keep Bank A completely clear of any other user I/O when using PVLA.
> - **Bank B is mostly free, but pins B3 through B24 carry FT+ data lines while the FT+ is fitted.** Use `B27`–`B78` for your own signals and other stacked Alchitry elements.
> - Onboard **USB-JTAG/UART** and **DDR3** also remain 100% free.
> - See the full pin-by-pin table in [`docs/PINOUT.md`](../../docs/PINOUT.md).

> ### Production Pt V2 (`PINOUT(V2)`) vs. First-Batch Alpha (`PINOUT(PT_ALPHA)`)
> This project defaults to Alchitry Labs' built-in `Constraints/ft_plus_v2.acf` (`PINOUT(V2)`, `ft_data[0] = R14`) for production **Alchitry Pt V2 100T** boards.
> If you have a first-batch alpha board (`PT_ALPHA`, `ft_data[0] = AB13`), swap `Constraints/ft_plus_v2.acf` in `pvla_lucid_demo.alp` for the included `constraint/ft_plus_v2_pt_alpha.acf` (`PINOUT(PT_ALPHA)`), and set `#C_BOARD(0)` in `source/alchitry_top.luc`.
>
> **Alchitry Au V2 (`AU_V2`, `xc7a35tftg256-2`):** Open the included `pvla_lucid_demo_au_v2.alp` (`"board": "Alchitry Au V2"`), which uses Alchitry Labs' built-in `Constraints/ft_plus_v2.acf` (`ft_data[0] = T8`). Plain `alchitry build` passes timing cleanly (`WNS +0.322 ns`, `WHS +0.055 ns`, 36/36 IOBUFs, 0 `Place 30-120`).

---

## Project Layout

```text
examples/alchitry-labs-lucid/
  pvla_lucid_demo.alp              # Alchitry Labs 2 project file (Alchitry Pt V2 100T)
  source/
    alchitry_top.luc               # Lucid V2 top: demo counter + 4-state FSM + LEDs + PVLA
    pvla/*.v                       # MIT-licensed PVLA Verilog core (copied from ip/pvla/hdl/)
  constraint/
    pvla_ft601_timing.acf          # Native XDC block: FT601 I/O delays, SLEW/DRIVE, IOB packing
    ft_plus_v2_pt_alpha.acf        # Optional FT+ pinout for first-batch PT_ALPHA boards
  tcl/
    build_vivado.tcl               # Timing-closure Vivado batch build (ExtraTimingOpt + AggressiveExplore)
  TUTORIAL.md
```

---

## Step 1 — Open in Alchitry Labs 2

1. Launch **Alchitry Labs 2** (verified with **Alchitry Labs V2.0.64**).
2. Choose **File -> Open Project...** and select `examples/alchitry-labs-lucid/pvla_lucid_demo.alp`.
3. In the project tree you will see:
   - `source/alchitry_top.luc` (top module)
   - `Conditioning/reset_conditioner.luc` (standard component)
   - `source/pvla/*.v` (the 13 MIT-licensed PVLA Verilog files)
   - `Constraints/alchitry.acf`, `Constraints/ft_plus_v2.acf`, and `constraint/pvla_ft601_timing.acf`

---

## Step 2 — Look at `source/alchitry_top.luc`

Alchitry Labs 2 supports instantiating Verilog modules directly from Lucid V2. In `source/alchitry_top.luc`, PVLA is instantiated once and wired straight to the top-level `ft_*` ports (including the bidirectional `inout ft_data[32]` and `inout ft_be[4]` buses):

```lucid
    pvla la (
        #C_NUM_CH(8),
        #C_SAMPLE_MHZ(200),
        #C_PRETRIG_BRAM(16),
        #C_TRIG_STAGES(4),
        #C_PHY(0),
        #C_BOARD(1),
        #C_HAS_AXI(0),
        #C_PAD_MODE(0),
        #C_INPUT_PATH(0),
        #C_DEFAULT_SOURCE(2),   // 2 = sample probe_i[15:0] (your Lucid signals)
        .clk(clk),
        .rst_n(rst_n),
        .ft_clk(ft_clk),
        .ft_data(ft_data),
        .ft_be(ft_be)
    )
```

Note that `#C_NUM_CH(8)` and `#C_SAMPLE_MHZ(200)` are only the **power-up defaults** — `probe_i` is always 16 bits wide, and PulseView switches capture width and sample rate at runtime without rebuilding:
- **4-bit @ 400 MS/s** (`D0..D3`)
- **8-bit @ 200 MS/s** (`D0..D7`)
- **16-bit @ 100 / 50 / 25 / 10 MS/s** (`D0..D15`)

The demo drives a 12-bit free-running 100 MHz counter, a 4-state Lucid FSM (`IDLE -> LOAD -> RUN -> DONE`), a 1-cycle trigger strobe (`demo_cnt.q[7:0] == 8h5A`), and a slow square wave onto `probe_i[15:0]`:

```lucid
        // Wire internal signals to PVLA's 16-bit probe bus:
        //   D0..D11  : 12-bit free-running 100 MHz counter
        //   D12..D13 : 2-bit FSM state (IDLE=0, LOAD=1, RUN=2, DONE=3)
        //   D14      : 1-cycle strobe when counter[7:0] == 0x5A
        //   D15      : slow square wave (counter[15], ~1.53 kHz)
        probe_bus = c{demo_cnt.q[15], match_pulse, fsm.q, demo_cnt.q[11:0]}
        la.probe_i = probe_bus
```

The onboard LEDs follow the shared Pt V2 status convention (driven directly in Lucid):
- `led[0]` — **ID 2 blink pattern** (two 100 ms blinks, then 500 ms off, repeating)
- `led[1]` — PVLA MMCM lock (`la.mmcm_locked_o`)
- `led[2]` — PVLA armed (`la.status_o[0]`)
- `led[3]` — PVLA triggered (`la.status_o[1]`)
- `led[7:4]` — build version `4'b0001` (`led[4]` lit)

---

## Step 3 — Scope Your Own Lucid Signals

To probe your own Lucid module instead of the demo counter, replace the `probe_bus = c{...}` line in `source/alchitry_top.luc` with any 16 internal signals (pad unused upper bits with `0`):

```lucid
        probe_bus = c{my_spi.done, my_spi.sck, my_spi.mosi, my_spi.cs_n, my_bus[11:0]}
        la.probe_i = probe_bus
```

Tips:
- Put the signals you want to inspect at **400 MS/s** on `D0..D3` (4-bit mode) and **200 MS/s** on `D0..D7` (8-bit mode).
- All 16 bits are available at **100 / 50 / 25 / 10 MS/s**.
- Keep your external I/O on **Bank B `B27`–`B78`** (never Bank A or Bank B `B3`–`B24`, which belong to the Ft+ board).

---

## Step 4 — Build the Bitstream

### Option A — One-Click Build in Alchitry Labs 2 (IDE or CLI)

Click **Build** (hammer icon) in Alchitry Labs 2, or run from the CLI:

```bash
alchitry check examples/alchitry-labs-lucid/pvla_lucid_demo.alp
alchitry build examples/alchitry-labs-lucid/pvla_lucid_demo.alp
```

This translates `alchitry_top.luc` -> `build/source/alchitry_top.sv`, emits `build/constraint/alchitry.xdc` (including the `native { ... }` FT601 timing, IOB packing, and bounded quasi-static trigger config CDC rules), and closes timing cleanly on its own with **no custom Tcl**:

| Variant | Pinout | WNS | WHS | FT601 IOBUFs | `Place 30-120` |
|---|---|---:|---:|---:|---:|
| **Production Pt V2** (default) | `Constraints/ft_plus_v2.acf` (`PINOUT(V2)`, `ft_data[0] = R14`) | **+0.140 ns** | **+0.060 ns** | **36 / 36** | **0** |
| **First-Batch Alpha (`PT_ALPHA`)** | `constraint/ft_plus_v2_pt_alpha.acf` (`PINOUT(PT_ALPHA)`, `ft_data[0] = AB13`) | **+0.028 ns** | **+0.089 ns** | **36 / 36** | **0** |

Outputs: `build/alchitry_pt_v2_100t.bin` and `build/vivado/pvla_lucid_demo.runs/impl_1/alchitry_top.bit`.

### Option B — Optional Standalone Vivado Batch Pass

If you want extra timing margin after heavy user logic additions, `tcl/build_vivado.tcl` runs `ExtraTimingOpt` + `AggressiveExplore` + post-route `phys_opt_design` on the Alchitry-generated `build/source/*.sv` and `build/constraint/*.xdc`:

```bash
vivado -mode batch -source examples/alchitry-labs-lucid/tcl/build_vivado.tcl
```

---

## Step 5 — Load to SRAM Only (Never Flash)

Always load into **volatile SRAM** so you never overwrite the board's QSPI boot image:

- **With Alchitry Labs 2 (GUI):** Click **Load to RAM** (hollow arrow — *not* Load to Flash).
- **With Alchitry CLI (RAM / volatile mode):**
  ```bash
  alchitry load -r examples/alchitry-labs-lucid/build/alchitry_pt_v2_100t.bin
  ```
- **With `openFPGALoader` (SRAM-only, never `-f` / `--write-flash`):**
  ```bash
  openFPGALoader --fpga-part xc7a100tfgg484 --write-sram \
    examples/alchitry-labs-lucid/bitstreams/pvla_lucid_demo_pt_v2.bit
  ```

After loading, check the onboard LEDs:
- `led[0]` blinks twice quickly then pauses 0.5 s (ID 2 heartbeat).
- `led[1]` is solid ON (PVLA MMCM locked to `ft_clk`).
- `led[4]` is solid ON (version `4'b0001`).

---

## Step 6 — Capture in PulseView (`pulseview-pvla`)

1. Connect the **Ft+ USB3** cable to your host running the PVLA PulseView overlay (`pulseview-pvla` — see [`drivers/libsigrok-pvla-gpl/README.md`](../../drivers/libsigrok-pvla-gpl/README.md)).
2. Launch `pulseview-pvla` and select the **PVLA** device.
3. Click the **Width & Prefill** toolbar icon to pick your capture mode at runtime:
   - Try **16-bit @ 100 MS/s** first to see all 16 demo channels (`D0..D11` counter, `D12..D13` FSM, `D14` `0x5A` strobe, `D15` slow square wave).
   - Switch to **8-bit @ 200 MS/s** or **4-bit @ 400 MS/s** anytime without rebuilding the FPGA.
4. Click the **PVLA Trigger** toolbar icon to open the trigger popup:
   - Check **Use pattern**.
   - In 16-bit mode, set `D14 = 1` (triggers right on the `0x5A` match strobe) — or in 8-bit mode, set `D7..D0 = 0 1 0 1 1 0 1 0` (`0x5A`).
   - Click **Apply** (or use **Clear / Disable** for an immediate untriggered capture).
5. Click **Run** in PulseView. `led[2]` (armed) and `led[3]` (triggered) will flash as the capture completes, and your internal Lucid waveforms will appear in PulseView.

For multi-stage sequential triggers and pre-trigger depth tuning, see [`docs/TRIGGERING.md`](../../docs/TRIGGERING.md).

---

## Troubleshooting

- **`alchitry check` warns `Port "m_axis_tdata" ... is never read` or `The module "pvla_capture" is not used`:**
  Expected and harmless. Alchitry Labs 2 only inspects the top-level Verilog interface (`pvla.v`) and does not descend into Verilog-to-Verilog hierarchy (`pvla_capture.v`, etc.), and the unused AXI-Lite/AXIS ports are intentionally left unread when `C_PHY=0, C_HAS_AXI=0`.
- **Why `constraint/pvla_ft601_timing.acf` uses a `native { ... }` block instead of a `.xdc` file:**
  Alchitry Labs V2.0.64 emits a warning (`xdc constraints are not supported yet`) for standalone `.xdc` files in `.alp`, whereas `native { ... }` inside `.acf` is first-class and gets merged cleanly into `build/constraint/alchitry.xdc`.
- **Why `source/pvla/*.v` comments are plain ASCII:**
  Alchitry Labs V2.0.64's Verilog lexer rejects non-ASCII UTF-8 punctuation (such as em-dashes) even inside `//` comments. The copied files in `source/pvla/` have those comment characters normalized to ASCII while keeping identical RTL.
- **How `constraint/pvla_ft601_timing.acf` closes timing in plain `alchitry build`:**
  The trigger configuration registers (`lvl_val_r`, `lvl_care_r`, `edge_r`, `pw_min_r`, `pw_max_r`) are written over FT601 (`100 MHz ft_clk`) before `ARM` and held constant during capture in `samp_clk` (`200 MHz`). Bounding that real CDC path with `set_max_delay -datapath_only 8.000` lets default Alchitry Labs place/route close cleanly (`+0.140 ns` WNS on production Pt V2, `+0.028 ns` WNS on `PT_ALPHA`).
- **Bank A pin conflict errors:**
  Remove any user pin assignments on Bank A — Bank A is dedicated to the Ft+ FT601 bridge. Move user I/O to Bank B `B27`–`B78`.
- **Garbled data or no FT601 response on a first-batch Pt V2 (`PT_ALPHA`):**
  First-batch alpha Pt V2 boards swap `ft_data[0..13]` compared to production Pt V2. Switch `Constraints/ft_plus_v2.acf` to `constraint/ft_plus_v2_pt_alpha.acf` in `pvla_lucid_demo.alp` and set `#C_BOARD(0)`.
