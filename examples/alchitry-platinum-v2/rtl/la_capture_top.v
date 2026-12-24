`timescale 1ns / 1ps
// First-batch Alchitry Pt V2 (PT_ALPHA) + Ft+ bench wrapper.
// Uses the consolidated catalog IP capture RTL:
//   pvla_clk_wiz  — MMCM 100/200/400 from ft_clk
//   ft601_reset   — FT601 RESET_N / fabric reset
//   pvla_capture  — 8 ch packer, FIFO36 dump, IOBUF 245, 8-bit pattern lock
//
// 8 ch / 200 MS/s uses clk200 directly. The catalog IP BUFGMUX tree
// (BUFG -> BUFGMUX -> BUFGMUX) fails Place 30-120 on this part, so this
// example does not instantiate that cascade. No DDR3 / MIG. SRAM only.
module la_capture_top (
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

    wire clk100, clk200, clk400, mmcm_locked;
    wire clk_out4, clk_out5, clk_out6, clk_out7;
    wire rst_ft;
    wire samp_clk = clk200;
    wire samp_rst = rst_ft | ~mmcm_locked;

    pvla_clk_wiz u_clk_wiz (
        .clk_in1  (ft_clk),
        .reset    (~rst_n),
        .clk_out1 (clk100),
        .clk_out2 (clk200),
        .clk_out3 (clk400),
        .clk_out4 (clk_out4),
        .clk_out5 (clk_out5),
        .clk_out6 (clk_out6),
        .clk_out7 (clk_out7),
        .locked   (mmcm_locked)
    );

    ft601_reset #(
        .HOLD_CYCLES(100000)
    ) u_reset (
        .clk_board   (clk),
        .rst_n_async (rst_n),
        .ft_clk      (ft_clk),
        .ft_reset    (ft_reset),
        .rst_ft      (rst_ft)
    );

    assign ft_wakeup = 1'b1;

    wire        overflow_sticky;
    wire        fifo_empty;
    wire        fifo_full;
    wire        tx_active;
    wire [1:0]  source_sel;
    wire        armed;
    wire        triggered;
    wire        cap_done;
    wire [31:0] overflow_cnt;
    wire [31:0] drop_cnt;
    wire [31:0] m_axis_tdata;
    wire        m_axis_tvalid;
    wire        m_axis_tlast;

    pvla_capture #(
        .C_PHY            (0),
        .C_HAS_AXI        (0),
        .C_NUM_CH         (8),
        .C_SAMPLE_MHZ     (200),
        .C_INPUT_PATH     (0),
        .C_PAD_MODE       (0),
        .C_DEFAULT_SOURCE (2'd0)
    ) u_cap (
        .cap_clk         (ft_clk),
        .cap_rst         (rst_ft),
        .samp_clk        (samp_clk),
        .samp_rst        (samp_rst),
        .clk100          (clk100),
        .clk200          (clk200),
        .clk400          (clk400),
        .mmcm_locked     (mmcm_locked),
        .probe_i         (8'd0),
        .cmd_valid       (1'b0),
        .cmd_data        (32'd0),
        .ft_data         (ft_data),
        .ft_be           (ft_be),
        .ft_rxf          (ft_rxf),
        .ft_txe          (ft_txe),
        .ft_oe           (ft_oe),
        .ft_rd           (ft_rd),
        .ft_wr           (ft_wr),
        .m_axis_tdata    (m_axis_tdata),
        .m_axis_tvalid   (m_axis_tvalid),
        .m_axis_tready   (1'b1),
        .m_axis_tlast    (m_axis_tlast),
        .overflow_sticky (overflow_sticky),
        .fifo_empty      (fifo_empty),
        .fifo_full       (fifo_full),
        .tx_active       (tx_active),
        .source_sel      (source_sel),
        .armed           (armed),
        .triggered       (triggered),
        .cap_done        (cap_done),
        .overflow_cnt    (overflow_cnt),
        .drop_cnt        (drop_cnt)
    );

    reg [24:0] blink_board;
    reg [24:0] blink_ft;
    always @(posedge clk)
        blink_board <= blink_board + 1'b1;
    always @(posedge ft_clk)
        blink_ft <= blink_ft + 1'b1;

    assign led[0] = blink_board[24];
    assign led[1] = blink_ft[24];
    assign led[2] = ~rst_ft;
    assign led[3] = tx_active;
    assign led[4] = fifo_empty;
    assign led[5] = overflow_sticky;
    assign led[6] = armed;
    assign led[7] = triggered;

    (* keep = "true" *) wire        fifo_full_keep = fifo_full;
    (* keep = "true" *) wire        cap_done_keep = cap_done;
    (* keep = "true" *) wire [1:0]  source_keep = source_sel;
    (* keep = "true" *) wire [31:0] ovf_cnt_keep = overflow_cnt;
    (* keep = "true" *) wire [31:0] drop_cnt_keep = drop_cnt;
    (* keep = "true" *) wire [31:0] axis_keep = m_axis_tdata;
    (* keep = "true" *) wire        axis_v_keep = m_axis_tvalid;
    (* keep = "true" *) wire        axis_l_keep = m_axis_tlast;
    (* keep = "true" *) wire        clk400_keep = clk400;
    (* keep = "true" *) wire        clk_unused_keep =
        clk_out4 ^ clk_out5 ^ clk_out6 ^ clk_out7;

endmodule
