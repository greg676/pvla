`timescale 1ns / 1ps
// First-batch Alchitry Pt V2 (PT_ALPHA) wrapper around catalog IP
// greg676:user:pvla:1.0. Instantiates the packaged core, not a copy of
// the PHY RTL. Board LEDs:
//   led[0] P19  ~2 Hz heartbeat (clearly slower than an ~11.9 Hz blink)
//   led[1] P20  MMCM lock
//   led[2] T21  armed
//   led[3] R19  triggered
//   led[4] V22  overflow
//   led[5] U21  capture done
//   led[6] T20  TX active
//   led[7] W20  FT601 clock heartbeat (~1.5 Hz from ft_clk)
//
// C_PHY=0 / C_HAS_AXI=0 / C_SAMPLE_CLK_SRC=0 so the catalog stub exposes
// clk/rst_n, probe_i, status, and FT601 pads. SRAM / JTAG only. No DDR3.
module pvla_pt_alpha_top (
    input  wire        clk,
    input  wire        rst_n,
    output wire [7:0]  led,

    input  wire        ft_clk,
    inout  wire [31:0] ft_data,
    inout  wire [3:0]  ft_be,
    input  wire        ft_rxf,
    input  wire        ft_txe,
    output wire        ft_oe,
    output wire        ft_rd,
    output wire        ft_wr,
    output wire        ft_reset,
    output wire        ft_wakeup
);

    wire [7:0] status;
    wire       mmcm_locked;

    // Catalog instance. Customization lives in the .xci created by
    // tcl/build_pt_alpha_catalog.tcl:
    //   C_BOARD=0 PT_ALPHA, C_NUM_CH=8, C_SAMPLE_MHZ=200,
    //   C_PRETRIG_BRAM=16, C_TRIG_STAGES=4.
    pvla_0 u_pvla (
        .clk            (clk),
        .rst_n          (rst_n),
        .probe_i        (8'd0),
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

    // 100 MHz board clock: toggle every 25e6 cycles = 2.00 Hz blink.
    localparam integer HB_HALF_CYCLES = 25_000_000;
    reg [24:0] hb_cnt;
    reg        hb_led;
    always @(posedge clk) begin
        if (!rst_n) begin
            hb_cnt <= 25'd0;
            hb_led <= 1'b0;
        end else if (hb_cnt == HB_HALF_CYCLES[24:0] - 25'd1) begin
            hb_cnt <= 25'd0;
            hb_led <= ~hb_led;
        end else
            hb_cnt <= hb_cnt + 25'd1;
    end

    reg [25:0] ft_hb;
    always @(posedge ft_clk)
        ft_hb <= ft_hb + 26'd1;

    assign led[0] = hb_led;
    assign led[1] = mmcm_locked;
    assign led[2] = status[0]; // armed
    assign led[3] = status[1]; // triggered
    assign led[4] = status[3]; // overflow
    assign led[5] = status[2]; // cap_done
    assign led[6] = status[6]; // tx_active
    assign led[7] = ft_hb[25];

    (* keep = "true" *) wire [7:0] status_keep = status;

endmodule
