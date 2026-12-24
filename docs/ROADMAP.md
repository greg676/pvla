# Roadmap — Logic analyzer parity for an internal FPGA IP

Target bar: 4/8/16-bit capture at 400/200/100 MS/s, multi-stage FPGA hardware trigger, pre-trigger buffer, clean stop-on-capture, browser/CLI/Python host, PulseView export, sigrok decoders, and an AI-agent MCP server.

## Now (this repository)

| Item | State |
|---|---|
| Vivado IP Wizard, 4/8/16 width, 400/200/100 MS/s | Packaged; wizard structural checks pass; Vivado GUI smoke still needed |
| BRAM-only capture, DDR left free | In tree |
| 8-ch @ 200 MS/s live baseline | Example capture top from PR #38 |
| 8-bit fabric pattern lock + stop after 4 KiB dump | PR #42 RTL in tree; sim expected; **SRAM load blocked on Verilog review** |
| CLI / Python capture and `.sr` export | `host/` |
| PulseView / sigrok overlay | GPL directory |
| MIT core license | Root `LICENSE` |

## Next, without breaking the clean baseline

### Pre-trigger BRAM (reuse PR #36)

PR #36 added a Customize IP slider `C_PRETRIG_BRAM` (4–40 RAMB36, default 16 → 64 KiB circular buffer). Ping-pong stayed 2 RAMB36 / 4 KiB. That GUI and the derived `C_PRETRIG_SAMPLES` can be brought forward after the #42 stop-on-capture path is reviewed. Do not wire lookback as a freeze-dump; live Au streaming failed when dump start waited on independent-bank flags.

### Edge trigger and circular pre-trigger (reuse closed PR #4)

PR #4 implemented rising/falling/both/immediate edge trigger, circular BRAM pre-trigger, configurable post-trigger count, START/STOP/CFG host words, and a LAT3 dump header with trigger position. That work targeted the older Pt capture top. Reuse the trigger FSM, circular buffer, and overflow/drop counters on the Au/IP path. Leave the Pt DDR3 tap behind.

### Multi-stage hardware trigger

The current fabric lock is one 8-bit packed-byte compare. Parity needs edges, levels, pulse widths, and up to four stages. Sequential stages 0–7 were previously rejected for the PulseView applet; matching a multi-stage hardware trigger means revisiting that decision for the FPGA path only. Decoder-output triggers stay on the host.

### Pre-trigger depth

Parity wants at least 16k samples of pre-trigger. Default #36 depth (16 RAMB36) already exceeds that at 32-bit words; the missing piece is connecting the circular buffer to the reviewed lock/stop path.

### Host

- Wire Run to OUT ARM/QUERY so capture actually stops.
- Browser GUI and CLI/Python already started; PulseView remains the export/decoder path.
- MCP server and agent skill are not in the source PRs and still need to be written.

## Out of scope for the core IP

- DDR3 / MIG7 deep capture
- Using the FPGA USB-JTAG link as the sample pipe
- Board ports unrelated to FT601 bring-up
