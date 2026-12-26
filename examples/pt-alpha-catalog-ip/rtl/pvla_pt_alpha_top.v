`timescale 1ns / 1ps
// First-batch Alchitry Pt V2 (PT_ALPHA) wrapper around catalog IP
// greg676:user:pvla:1.0.
// Shared Pt V2 LED standard:
//   led[0] P19  1.00 Hz heartbeat (toggle every 50_000_000 of 100 MHz clk)
//   led[1] P20  MMCM lock
//   led[2] T21  armed
//   led[3] R19  triggered
//   led[4:7]    4-bit build version, LSB on led[4]. Version 1 = 4'b0001.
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

    localparam [3:0] PVLA_BUILD_VERSION = 4'b0001;

    wire [7:0] status;
    wire       mmcm_locked;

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

    localparam integer HB_HALF_CYCLES = 50_000_000;
    reg [25:0] hb_cnt;
    reg        hb_led;
    always @(posedge clk) begin
        if (!rst_n) begin
            hb_cnt <= 26'd0;
            hb_led <= 1'b0;
        end else if (hb_cnt == HB_HALF_CYCLES[25:0] - 26'd1) begin
            hb_cnt <= 26'd0;
            hb_led <= ~hb_led;
        end else
            hb_cnt <= hb_cnt + 26'd1;
    end

    assign led[0]   = hb_led;
    assign led[1]   = mmcm_locked;
    assign led[2]   = status[0];
    assign led[3]   = status[1];
    assign led[7:4] = PVLA_BUILD_VERSION;

    (* keep = "true" *) wire [7:0] status_keep = status;

endmodule
