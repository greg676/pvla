# Roadmap — Logic analyzer parity for an internal FPGA IP

Target bar: 4/8/16-bit capture at 400/200/100 MS/s, multi-stage FPGA hardware trigger, pre-trigger buffer, clean stop-on-capture, browser/CLI/Python host, PulseView export, sigrok decoders, and an AI-agent MCP server.

## Now (this repository)

| Item | State |
|---|---|
| Vivado IP Wizard, 4/8/16 width, 400/200/100 MS/s | Packaged; wizard structural checks pass; Vivado GUI smoke still needed |
| BRAM-only capture, DDR left free | In tree |
| 8-ch @ 200 MS/s live baseline | Example capture top from PR #38 |
| 8-bit fabric pattern lock + stop after 4 KiB dump | PR #42 RTL in tree; sim expected; **SRAM load blocked on Verilog review** |
| CLI / Python capture and `.sr` export | `host/` CFG/ARM/QUERY/ABORT, multi-stage trigger, trigger metadata |
| 4-stage hardware trigger + circular pre-trigger BRAM | In tree; Icarus TBs PASS |
| PulseView / sigrok overlay | GPL directory |
| MIT core license | Root `LICENSE` |

## Next, without breaking the clean baseline

### Host

- Browser GUI still open; CLI/Python now CFG/ARM/QUERY/ABORT with `.sr` trigger metadata.
- PulseView remains the export/decoder path.
- MCP server and agent skill are not in the source PRs and still need to be written.

## Out of scope for the core IP

- DDR3 / MIG7 deep capture
- Using the FPGA USB-JTAG link as the sample pipe
- Board ports unrelated to FT601 bring-up
