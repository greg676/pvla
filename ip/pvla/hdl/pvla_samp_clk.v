`timescale 1ns / 1ps
// 7-series-legal sample-clock select for PVLA.
//
// C_NUM_CH is a wizard / elaboration constant:
//   16 ch -> clk100 (100 MHz, halfword clock)
//    8 ch -> clk200 (200 MHz, byte clock)
//    4 ch -> clk400 (400 MHz, nibble clock)
//
// Each MMCM output is already on a BUFG in pvla_clk_wiz. This select is a
// generate-time wire, so synthesis keeps MMCM -> BUFG -> samp_clk.
//
// Do not cascade those BUFGs into BUFGMUX / BUFGMUX_CTRL. Artix-7
// Place 30-120 ("Sub-optimal placement for a BUFG-BUFG cascade pair")
// fires on BUFG -> BUFGMUX -> BUFGMUX: 7-series BUFG cascade is only
// legal between adjacent BUFGCTRL sites in the same half, and a
// two-stage mux fed by three already-buffered MMCM clocks cannot
// satisfy that adjacency graph on xc7a35t or xc7a100t.
//
// Runtime 400/200/100 switching is not part of the catalog IP. The
// wizard picks width and rate at customization. C_SAMPLE_DIV still
// divides the selected clock in fabric.
module pvla_samp_clk #(
    parameter integer C_NUM_CH = 8
) (
    input  wire clk100,
    input  wire clk200,
    input  wire clk400,
    output wire samp_clk
);
    // Runtime-switchable capture core (pvla_capture) assumes
    // samp_clk = clk200 for every width: 16-bit @ 100 MS/s and
    // 8-bit @ 100/50/20 MS/s are clock-enable dividers on clk200,
    // and 4-bit @ 400 MS/s is a clk400 -> clk200 2:1 deserializer.
    // Selecting clk100 when C_NUM_CH == 16 would halve every runtime
    // sample rate, so the core clock is always clk200. C_NUM_CH only
    // sets the probe_i width and the default width mode.
    (* keep = "true" *) wire unused_width = clk100 | clk400 | (C_NUM_CH != 0);
    assign samp_clk = clk200;
endmodule
