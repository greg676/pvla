`timescale 1ns / 1ps
// Stream packed 8-bit LA samples through two 4 KiB FIFO36 banks, then the
// PR #18 FT601 PHY. IOBUF 245 (ALWAYS_DRIVE=0) so host OUT can land after
// a 4 KiB WR. Not TX-forever: IDLE holds WR, clocks one OUT command, dumps
// one occupancy burst, holds WR, clocks the next OUT, then status IN and
// optional re-ARM.
//
// Host OUT word (LE, BE=0xF):
//   [7:0]   opcode  0x00 ABORT  0x01 ARM  0x02 QUERY
//   [15:8]  8-bit pattern (packed D0-D7)
//   [23:16] trigger_line_pct 0-100 (stored, host cursor; not a sequencer)
//   [31:24] magic 0x50 ('P') — ignore the word if this is wrong
//
// Status IN word (LE, BE=0xF) after a command that follows a dump, and
// after QUERY/ABORT even before the first dump:
//   [0]     locked
//   [1]     overflow
//   [2]     dumped (completed a 4 KiB IN this ARM)
//   [3]     will_arm (this command is ARM / re-ARM)
//   [15:8]  pattern
//   [31:16] lock_index in this 4 KiB dump (0..4095), or 0xFFFF if !locked
//
// Dump start is still occupancy queued >= 1024, xfer always, gated
// counter. Do not pause the packer on TXE. Do not use filled[rd_bank]
// && pp_valid (04806aa 0 USB). Sampler enable is wr_ready && rate_div,
// not PHY tx_ready / TXE.
module la_capture_core #(
    parameter [1:0] SOURCE = 2'd0
) (
    input  wire        ft_clk,
    input  wire        rst,

    inout  wire [31:0] ft_data,
    inout  wire [3:0]  ft_be,
    input  wire        ft_rxf,
    input  wire        ft_txe,
    output wire        ft_oe,
    output wire        ft_rd,
    output wire        ft_wr,

    output wire        overflow_sticky,
    output wire        fifo_empty,
    output wire        tx_active,
    output wire [1:0]  source_sel,
    output wire        armed,
    output wire        locked
);

    localparam [7:0] CMD_MAGIC = 8'h50;
    localparam [7:0] CMD_ABORT = 8'h00;
    localparam [7:0] CMD_ARM   = 8'h01;
    localparam [7:0] CMD_QUERY = 8'h02;

    localparam [1:0] ST_IDLE   = 2'd0;
    localparam [1:0] ST_FILL   = 2'd1;
    localparam [1:0] ST_DUMP   = 2'd2;
    localparam [1:0] ST_STATUS = 2'd3;

    wire [7:0]  s0, s1, s2, s3;
    wire [31:0] samp_word;
    wire        wr_ready;
    wire [31:0] pp_data;
    wire        pp_valid;
    wire        phy_ready;
    wire        dump_active;
    wire [31:0] rx_data;
    wire [3:0]  rx_be;
    wire        rx_valid;

    reg  [1:0]  st;
    reg         dumping;
    reg [11:0]  queued;
    reg [9:0]   beat;
    reg         rx_ready_r;
    reg [7:0]   pattern_r;
    reg [7:0]   pct_r;
    reg         locked_r;
    reg [15:0]  lock_idx_r;
    reg [15:0]  dump_samp_r;
    reg         dumped_r;
    reg         pending_arm;
    reg         ovf_r;

    wire filling = (st == ST_FILL);
    wire cmd_ok  = rx_valid && (rx_data[31:24] == CMD_MAGIC);
    wire [7:0] cmd_op  = rx_data[7:0];
    wire [7:0] cmd_pat = rx_data[15:8];
    wire [7:0] cmd_pct = (rx_data[23:16] > 8'd100) ? 8'd100 : rx_data[23:16];
    wire cmd_is_arm    = cmd_ok && (cmd_op == CMD_ARM);
    wire cmd_is_query  = cmd_ok && (cmd_op == CMD_QUERY);
    wire cmd_is_abort  = cmd_ok && (cmd_op == CMD_ABORT);

    // 100 MHz ft_clk, one 32-bit word every 2 clocks = 50 Mword/s =
    // 200 MS/s at 4 samples/word. Freeze the divider when not filling
    // so a later wr_ready does not glitch two enables in a row.
    reg rate_div;
    always @(posedge ft_clk) begin
        if (rst)
            rate_div <= 1'b0;
        else if (wr_ready && filling)
            rate_div <= ~rate_div;
    end

    wire pat_en = filling && wr_ready && rate_div;

    wire push     = pat_en;
    wire pop      = dumping && pp_valid && phy_ready;
    wire [31:0] status_word;
    wire        status_fire = (st == ST_STATUS) && phy_ready;
    wire        tx_valid    = dumping ? pp_valid : (st == ST_STATUS);
    wire [31:0] tx_data     = dumping ? pp_data  : status_word;

    wire        cmp_hit;
    wire [1:0]  cmp_off;

    la_pattern_cmp u_cmp (
        .word    (pp_data),
        .pattern (pattern_r),
        .hit     (cmp_hit),
        .byte_off(cmp_off)
    );

    assign status_word = {
        locked_r ? lock_idx_r : 16'hFFFF,
        pattern_r,
        4'b0000,
        pending_arm,
        dumped_r,
        ovf_r,
        locked_r
    };

    always @(posedge ft_clk) begin
        if (rst) begin
            st          <= ST_IDLE;
            dumping     <= 1'b0;
            queued      <= 12'd0;
            beat        <= 10'd0;
            rx_ready_r  <= 1'b1;
            pattern_r   <= 8'd0;
            pct_r       <= 8'd50;
            locked_r    <= 1'b0;
            lock_idx_r  <= 16'd0;
            dump_samp_r <= 16'd0;
            dumped_r    <= 1'b0;
            pending_arm <= 1'b0;
            ovf_r       <= 1'b0;
        end else begin
            case ({push, pop})
                2'b10: queued <= queued + 12'd1;
                2'b01: queued <= queued - 12'd1;
                default: ;
            endcase

            if (overflow_sticky)
                ovf_r <= 1'b1;

            if (dumping && pop) begin
                if (!locked_r && cmp_hit) begin
                    locked_r   <= 1'b1;
                    lock_idx_r <= dump_samp_r + {14'd0, cmp_off};
                end
                dump_samp_r <= dump_samp_r + 16'd4;
            end

            case (st)
                ST_IDLE: begin
                    dumping     <= 1'b0;
                    beat        <= 10'd0;
                    rx_ready_r  <= 1'b1;
                    pending_arm <= 1'b0;
                    if (cmd_is_arm) begin
                        pattern_r   <= cmd_pat;
                        pct_r       <= cmd_pct;
                        rx_ready_r  <= 1'b0;
                        if (dumped_r) begin
                            pending_arm <= 1'b1;
                            st          <= ST_STATUS;
                        end else begin
                            locked_r    <= 1'b0;
                            lock_idx_r  <= 16'd0;
                            dump_samp_r <= 16'd0;
                            dumped_r    <= 1'b0;
                            ovf_r       <= 1'b0;
                            st          <= ST_FILL;
                        end
                    end else if (cmd_is_query || cmd_is_abort) begin
                        pattern_r  <= cmd_is_query ? cmd_pat : pattern_r;
                        pct_r      <= cmd_is_query ? cmd_pct : pct_r;
                        rx_ready_r <= 1'b0;
                        if (cmd_is_abort) begin
                            dumped_r    <= 1'b0;
                            pending_arm <= 1'b0;
                        end
                        st <= ST_STATUS;
                    end
                end

                ST_FILL: begin
                    rx_ready_r <= 1'b0;
                    dumping    <= 1'b0;
                    beat       <= 10'd0;
                    if (queued >= 12'd1024) begin
                        dumping <= 1'b1;
                        st      <= ST_DUMP;
                    end
                end

                ST_DUMP: begin
                    rx_ready_r <= 1'b0;
                    if (pop) begin
                        if (beat == 10'd1023) begin
                            beat        <= 10'd0;
                            dumping     <= 1'b0;
                            dumped_r    <= 1'b1;
                            rx_ready_r  <= 1'b1;
                            st          <= ST_IDLE;
                        end else
                            beat <= beat + 10'd1;
                    end
                end

                ST_STATUS: begin
                    rx_ready_r <= 1'b0;
                    dumping    <= 1'b0;
                    if (status_fire) begin
                        if (pending_arm) begin
                            pending_arm <= 1'b0;
                            locked_r    <= 1'b0;
                            lock_idx_r  <= 16'd0;
                            dump_samp_r <= 16'd0;
                            dumped_r    <= 1'b0;
                            ovf_r       <= 1'b0;
                            st          <= ST_FILL;
                        end else begin
                            rx_ready_r <= 1'b1;
                            st         <= ST_IDLE;
                        end
                    end
                end

                default: st <= ST_IDLE;
            endcase
        end
    end

    assign source_sel = SOURCE;
    assign samp_word  = {s3, s2, s1, s0};
    assign fifo_empty = ~pp_valid;
    assign tx_active  = dump_active || dumping || (st == ST_STATUS);
    assign armed      = filling || dumping;
    assign locked     = locked_r;

    // pct_r is stored for the host cursor (trigger line). Fabric lock is
    // the first packed-byte match in this 4 KiB dump, not a pretrig slide.
    (* keep = "true" *) wire [7:0] pct_keep = pct_r;

    la_pattern #(
        .SOURCE (SOURCE)
    ) u_pat (
        .clk    (ft_clk),
        .rst    (rst),
        .enable (pat_en),
        .s0     (s0),
        .s1     (s1),
        .s2     (s2),
        .s3     (s3)
    );

    la_pingpong_bram #(
        .WORDS (1024)
    ) u_pp (
        .clk             (ft_clk),
        .rst             (rst),
        .wr_data         (samp_word),
        .wr_valid        (pat_en),
        .wr_ready        (wr_ready),
        .tx_data         (pp_data),
        .tx_valid        (pp_valid),
        .tx_last         (),
        .tx_ready        (dumping && phy_ready),
        .overflow_sticky (overflow_sticky),
        .dump_active     (dump_active),
        .banks_full      ()
    );

    ft601_sync_fifo #(
        .ALWAYS_DRIVE   (0),
        .TX_BURST_WORDS (1024)
    ) u_phy (
        .ft_clk   (ft_clk),
        .rst      (rst),
        .ft_data  (ft_data),
        .ft_be    (ft_be),
        .ft_rxf   (ft_rxf),
        .ft_txe   (ft_txe),
        .ft_oe    (ft_oe),
        .ft_rd    (ft_rd),
        .ft_wr    (ft_wr),
        .rx_data  (rx_data),
        .rx_be    (rx_be),
        .rx_valid (rx_valid),
        .rx_ready (rx_ready_r),
        .tx_data  (tx_data),
        .tx_be    (4'hF),
        .tx_valid (tx_valid),
        .tx_ready (phy_ready)
    );

    (* keep = "true" *) wire [31:0] rx_data_keep  = rx_data;
    (* keep = "true" *) wire [3:0]  rx_be_keep    = rx_be;
    (* keep = "true" *) wire        rx_valid_keep = rx_valid;

endmodule
