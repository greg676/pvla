# PVLA Reserved Pin Map — First-Batch Alchitry Pt V2 (`PT_ALPHA`)

Every pin listed below is taken directly from [`examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc`](../examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc) and verified against Vivado 2025.2 `report_io` (`xc7a100tfgg484-2`).

> **Board revision note:** This map is for the **first-batch Alchitry Pt V2 (`PT_ALPHA`, `ft_data[0] = AB13`)** with an **Alchitry FT+ (FT601 USB3)** board mounted on the **A-bank connector**. Production Pt V2 (`PT_V2`, `DATA[0] = R14`) uses a different Ft+ pinout.

## Summary: Reserved vs. Free for Your Design

Bank B is mostly free, but pins B3 through B24 carry FT+ data lines while the FT+ is fitted.

| Resource / Connector | Status | Count | Notes |
|---|---|---|---|
| **Alchitry Bank A connector (FT+ FT601)** | **Reserved (Required)** | 28 pins | FT601 clock, control signals, byte enables, and `ft_data[31:16]`. **Keep Bank A completely clear of your own design I/O.** |
| **Onboard system (`clk`, `rst_n`)** | **Reserved (Required)** | 2 pins | `W19` (100 MHz board oscillator) and `N15` (active-low reset). |
| **Onboard LEDs (`led[0..7]`)** | **Optional Status** | 8 pins | Driven by `pvla_led_id2` for heartbeat/lock/armed/triggered status. Disconnect or remove `pvla_led_id2` to reclaim `P19..W20`. |
| **Alchitry Bank B connector (`B3`–`B24`, FT+)** | **Reserved (Required)** | 16 pins | Carries `ft_data[15:0]` while the FT+ is fitted. Do not assign user I/O to these pins. |
| **Alchitry Bank B connector (`B27`–`B78`)** | **Free for your design** | 36 pins | Untouched by PVLA and the FT+ — available for your own I/O and stacked Alchitry elements. |
| **DDR3 / MIG** | **Free for your design** | 100% free | PVLA buffers strictly in Artix-7 BRAM (default 16 RAMB36 = 64 KiB) and never instantiates MIG/DDR3. |
| **Onboard USB-JTAG / UART (`0403:6010`)** | **Free for your design** | 100% free | Untouched by PVLA; JTAG stays free for SRAM loading and UART stays free for your design. |

Total constrained pins in the reference top: **54 pins** (46 required + 8 optional LEDs) across Xilinx Artix-7 IO Banks **13** (14 pins), **14** (16 pins), and **35** (24 pins), all `LVCMOS33`.

---

## Complete Reserved Pin Table (All 54 Pins)

### 1. Onboard System Pins (Required — 2 pins)

| Signal | FPGA Pin | Xilinx IO Bank | Connector / Location | Dir / IOSTD | Purpose |
|---|---|---|---|---|---|
| `clk` | `W19` | Bank 14 | Onboard | IN / LVCMOS33 | 100 MHz board oscillator (MRCC) |
| `rst_n` | `N15` | Bank 14 | Onboard | IN / LVCMOS33 | Active-low board reset button |

### 2. Onboard Status LEDs (Optional — 8 pins, user can free)

| Signal | FPGA Pin | Xilinx IO Bank | Connector / Location | Dir / IOSTD | Purpose |
|---|---|---|---|---|---|
| `led[0]` | `P19` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Heartbeat ID 2 (2 quick blinks, 0.5 s off) |
| `led[1]` | `P20` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | MMCM locked indicator |
| `led[2]` | `T21` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Capture armed indicator |
| `led[3]` | `R19` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Trigger fired indicator |
| `led[4]` | `V22` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 0 |
| `led[5]` | `U21` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 1 |
| `led[6]` | `T20` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 2 |
| `led[7]` | `W20` | Bank 14 | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 3 |

### 3. FT601 Clock & Control Pins — Bank A Connector (Required — 8 pins)

| Signal | FPGA Pin | Xilinx IO Bank | Connector / Location | Dir / IOSTD | Purpose |
|---|---|---|---|---|---|
| `ft_clk` | `H4` | Bank 35 | Bank A (FT+) | IN / LVCMOS33 | FT601 100 MHz Sync 245 FIFO clock (MRCC) |
| `ft_rxf` | `N2` | Bank 35 | Bank A (FT+) | IN / LVCMOS33 | FT601 RX FIFO empty flag (active low) |
| `ft_txe` | `P2` | Bank 35 | Bank A (FT+) | IN / LVCMOS33 | FT601 TX FIFO full flag (active low) |
| `ft_wr` | `E3` | Bank 35 | Bank A (FT+) | OUT / LVCMOS33 (8 mA, FAST) | FT601 write strobe (active low) |
| `ft_oe` | `AB18` | Bank 14 | Bank A (FT+) | OUT / LVCMOS33 (8 mA, FAST) | FT601 output enable (active low) |
| `ft_rd` | `AA18` | Bank 14 | Bank A (FT+) | OUT / LVCMOS33 (8 mA, FAST) | FT601 read strobe (active low) |
| `ft_reset` | `AB21` | Bank 14 | Bank A (FT+) | OUT / LVCMOS33 (8 mA, SLOW) | FT601 reset control |
| `ft_wakeup` | `AB22` | Bank 14 | Bank A (FT+) | OUT / LVCMOS33 (8 mA, SLOW) | FT601 wakeup control |

### 4. FT601 Byte Enables — Bank A Connector (Required — 4 IOBUF pins)

| Signal | FPGA Pin | Xilinx IO Bank | Connector / Location | Dir / IOSTD | Purpose |
|---|---|---|---|---|---|
| `ft_be[0]` | `M2` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 byte enable 0 (IOBUF) |
| `ft_be[1]` | `M1` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 byte enable 1 (IOBUF) |
| `ft_be[2]` | `L1` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 byte enable 2 (IOBUF) |
| `ft_be[3]` | `F3` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 byte enable 3 (IOBUF) |

### 5. FT601 32-bit Bidirectional Data Bus — Bank B `B3`–`B24` & Bank A `A17`–`A42` (Required — 32 IOBUF pins)

| Signal | FPGA Pin | Xilinx IO Bank | Connector / Location | Dir / IOSTD | Purpose |
|---|---|---|---|---|---|
| `ft_data[0]` | `AB13` | Bank 13 | Bank B `B3` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 0 (IOBUF) |
| `ft_data[1]` | `AA13` | Bank 13 | Bank B `B5` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 1 (IOBUF) |
| `ft_data[2]` | `AA11` | Bank 13 | Bank B `B4` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 2 (IOBUF) |
| `ft_data[3]` | `AA10` | Bank 13 | Bank B `B6` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 3 (IOBUF) |
| `ft_data[4]` | `AB12` | Bank 13 | Bank B `B9` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 4 (IOBUF) |
| `ft_data[5]` | `AB11` | Bank 13 | Bank B `B11` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 5 (IOBUF) |
| `ft_data[6]` | `Y14` | Bank 13 | Bank B `B10` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 6 (IOBUF) |
| `ft_data[7]` | `W14` | Bank 13 | Bank B `B12` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 7 (IOBUF) |
| `ft_data[8]` | `AB15` | Bank 13 | Bank B `B15` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 8 (IOBUF) |
| `ft_data[9]` | `AA15` | Bank 13 | Bank B `B17` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 9 (IOBUF) |
| `ft_data[10]` | `W16` | Bank 13 | Bank B `B16` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 10 (IOBUF) |
| `ft_data[11]` | `W15` | Bank 13 | Bank B `B18` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 11 (IOBUF) |
| `ft_data[12]` | `AB17` | Bank 13 | Bank B `B21` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 12 (IOBUF) |
| `ft_data[13]` | `AB16` | Bank 13 | Bank B `B23` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 13 (IOBUF) |
| `ft_data[14]` | `V19` | Bank 14 | Bank B `B22` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 14 (IOBUF) |
| `ft_data[15]` | `V18` | Bank 14 | Bank B `B24` (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 15 (IOBUF) |
| `ft_data[16]` | `G4` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 16 (IOBUF) |
| `ft_data[17]` | `H3` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 17 (IOBUF) |
| `ft_data[18]` | `G3` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 18 (IOBUF) |
| `ft_data[19]` | `P5` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 19 (IOBUF) |
| `ft_data[20]` | `P4` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 20 (IOBUF) |
| `ft_data[21]` | `P6` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 21 (IOBUF) |
| `ft_data[22]` | `N5` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 22 (IOBUF) |
| `ft_data[23]` | `M6` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 23 (IOBUF) |
| `ft_data[24]` | `M5` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 24 (IOBUF) |
| `ft_data[25]` | `L5` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 25 (IOBUF) |
| `ft_data[26]` | `L4` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 26 (IOBUF) |
| `ft_data[27]` | `K6` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 27 (IOBUF) |
| `ft_data[28]` | `J6` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 28 (IOBUF) |
| `ft_data[29]` | `E2` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 29 (IOBUF) |
| `ft_data[30]` | `D2` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 30 (IOBUF) |
| `ft_data[31]` | `M3` | Bank 35 | Bank A (FT+) | INOUT / LVCMOS33 (8 mA, FAST) | FT601 data bit 31 (IOBUF) |

> **Important Vivado Block Design note:** Always use **Global** synthesis (`set_property synth_checkpoint_mode None [get_files pvla_bd.bd]`) so Vivado keeps all **36 FT601 `IOBUF`** tristate cells (`ft_data[31:0]` + `ft_be[3:0]`) bidirectional. Out-of-context (OOC) BD runs collapse tristates into output-only `OBUF`s and break USB3 communication.

---

# PVLA Reserved Pin Map — Alchitry Au V2 (`AU_V2`)

Every pin listed below is taken directly from [`examples/alchitry-au-v2/constraints/au_v2_board.xdc`](../examples/alchitry-au-v2/constraints/au_v2_board.xdc), [`ip/pvla/xdc/ftplus_ft601_au_v2.xdc`](../ip/pvla/xdc/ftplus_ft601_au_v2.xdc), and Alchitry Labs V2 2.0.64 (`AuV2Pin` + `Constraints/ft_plus_v2.acf`), and build-verified on `xc7a35tftg256-1` (Vivado 2025.2) and `xc7a35tftg256-2` (Alchitry Labs 2.0.64).

## Au V2 Summary: Reserved vs. Free for Your Design

| Resource / Connector | Status | Count | Notes |
|---|---|---|---|
| **Alchitry Bank A connector (`A3`–`A42`, FT+)** | **Reserved (Required)** | 28 pins | FT601 clock (`A41`), control, byte enables, and `ft_data[31:16]`. `A45`–`A78` (24 pins) are unused by the FT+ electrically, though physically under the Bank A header. |
| **Alchitry Bank B connector (`B3`–`B24`, FT+)** | **Reserved (Required)** | 16 pins | Carries `ft_data[15:0]` per `ft_plus_v2.acf`. Do not assign user I/O to `B3`–`B24` while the FT+ is mounted. |
| **Alchitry Bank B connector (`B27`–`B78`)** | **Free for your design** | 36 pins | Untouched by PVLA and the FT+ — available for your own I/O and stacked elements. |
| **Onboard system (`clk`, `rst_n`)** | **Reserved (Required)** | 2 pins | `N14` (100 MHz oscillator) and `P6` (active-low reset). |
| **Onboard LEDs (`led[0..7]`)** | **Optional Status** | 8 pins | `K13, K12, L14, L13, M15, M14, M12, P14`. Disconnect to reclaim. |
| **DDR3 / MIG & USB-JTAG/UART** | **Free for your design** | 100% free | PVLA uses BRAM only (default 16 of 50 RAMB36 = 32% of Au V2 BRAM). |

Total constrained pins in the Au V2 reference top: **54 pins** (46 required + 8 optional LEDs), all `LVCMOS33`.

## Au V2 Complete Reserved Pin Table (All 54 Pins)

### 1. Onboard System & Optional LEDs (10 pins)

| Signal | FPGA Pin | Connector / Location | Dir / IOSTD | Purpose |
|---|---|---|---|---|
| `clk` | `N14` | Onboard (`CLOCK`) | IN / LVCMOS33 | 100 MHz board oscillator |
| `rst_n` | `P6` | Onboard (`RESET`) | IN / LVCMOS33 | Active-low board reset button |
| `led[0]` | `K13` | Onboard LED (Optional) | OUT / LVCMOS33 | Heartbeat ID 2 (2 quick blinks, 0.5 s off) |
| `led[1]` | `K12` | Onboard LED (Optional) | OUT / LVCMOS33 | MMCM locked indicator |
| `led[2]` | `L14` | Onboard LED (Optional) | OUT / LVCMOS33 | Capture armed indicator |
| `led[3]` | `L13` | Onboard LED (Optional) | OUT / LVCMOS33 | Trigger fired indicator |
| `led[4]` | `M15` | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 0 |
| `led[5]` | `M14` | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 1 |
| `led[6]` | `M12` | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 2 |
| `led[7]` | `P14` | Onboard LED (Optional) | OUT / LVCMOS33 | Build version bit 3 |

### 2. FT601 Clock, Control & Byte Enables — Bank A (12 pins)

| Signal | FPGA Pin | Connector Pin | Dir / IOSTD | Purpose |
|---|---|---|---|---|
| `ft_clk` | `D4` | `A41` | IN / LVCMOS33 | FT601 100 MHz Sync 245 FIFO clock |
| `ft_wakeup` | `N6` | `A3` | OUT / LVCMOS33 (8 mA) | FT601 wakeup control |
| `ft_oe` | `P9` | `A4` | OUT / LVCMOS33 (8 mA, FAST) | FT601 output enable (active low) |
| `ft_reset` | `M6` | `A5` | OUT / LVCMOS33 (8 mA) | FT601 reset control |
| `ft_rd` | `N9` | `A6` | OUT / LVCMOS33 (8 mA, FAST) | FT601 read strobe (active low) |
| `ft_wr` | `J1` | `A9` | OUT / LVCMOS33 (8 mA, FAST) | FT601 write strobe (active low) |
| `ft_rxf` | `L2` | `A10` | IN / LVCMOS33 | FT601 RX FIFO empty flag (active low) |
| `ft_txe` | `L3` | `A12` | IN / LVCMOS33 | FT601 TX FIFO full flag (active low) |
| `ft_be[0]` | `H1` | `A15` | INOUT / LVCMOS33 (IOBUF) | FT601 byte enable 0 |
| `ft_be[1]` | `K3` | `A18` | INOUT / LVCMOS33 (IOBUF) | FT601 byte enable 1 |
| `ft_be[2]` | `K2` | `A16` | INOUT / LVCMOS33 (IOBUF) | FT601 byte enable 2 |
| `ft_be[3]` | `K1` | `A11` | INOUT / LVCMOS33 (IOBUF) | FT601 byte enable 3 |

### 3. FT601 32-bit Bidirectional Data Bus — Bank B `B3`–`B24` & Bank A `A17`–`A42` (32 IOBUF pins)

| Signal | FPGA Pin | Connector Pin | Signal | FPGA Pin | Connector Pin |
|---|---|---|---|---|---|
| `ft_data[0]` | `T8` | `B3` | `ft_data[16]` | `C4` | `A39` |
| `ft_data[1]` | `T7` | `B5` | `ft_data[17]` | `E3` | `A42` |
| `ft_data[2]` | `T10` | `B4` | `ft_data[18]` | `D3` | `A40` |
| `ft_data[3]` | `T9` | `B6` | `ft_data[19]` | `G2` | `A35` |
| `ft_data[4]` | `T5` | `B9` | `ft_data[20]` | `G1` | `A33` |
| `ft_data[5]` | `R5` | `B11` | `ft_data[21]` | `J5` | `A36` |
| `ft_data[6]` | `T12` | `B10` | `ft_data[22]` | `J4` | `A34` |
| `ft_data[7]` | `R12` | `B12` | `ft_data[23]` | `G5` | `A29` |
| `ft_data[8]` | `R7` | `B15` | `ft_data[24]` | `G4` | `A27` |
| `ft_data[9]` | `R6` | `B17` | `ft_data[25]` | `H5` | `A30` |
| `ft_data[10]` | `T13` | `B16` | `ft_data[26]` | `H4` | `A28` |
| `ft_data[11]` | `R13` | `B18` | `ft_data[27]` | `F2` | `A23` |
| `ft_data[12]` | `R8` | `B21` | `ft_data[28]` | `E1` | `A21` |
| `ft_data[13]` | `P8` | `B23` | `ft_data[29]` | `J3` | `A24` |
| `ft_data[14]` | `T15` | `B22` | `ft_data[30]` | `H3` | `A22` |
| `ft_data[15]` | `T14` | `B24` | `ft_data[31]` | `H2` | `A17` |
