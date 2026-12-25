`timescale 1ns / 1ps
// PVLA capture: all three packers live (4/8/16), mux by width, then
// 4 KiB ping-pong -> Lucid WR PHY. MMCM 400/200/100 clocks the nibble /
// byte / halfword shifters.
//
// C_PHY=0 FT601  — ft601_sync_fifo, TX_BURST_WORDS=1024
//                  C_PAD_MODE 0 = IOBUF 245 (default): host OUT command,
//                  one 4 KiB dump, status IN, re-ARM. Not TX-forever.
//                  C_PAD_MODE 1 = ALWAYS_DRIVE escape (old TX-only)
// C_PHY=1 STREAM — 32-bit AXI-Stream master
//
// One sample per samp_clk/C_SAMPLE_DIV. N samples fill one 32-bit USB word.
// Packed words land in cascaded FIFO36E1 FWFT banks (8 KiB).
// 14:51 dump: start at queued >= 1024, xfer always. Not
// filled[rd_bank] && pp_valid (04806aa 0 USB). Do not pause packer.
//
// Does not touch DDR3 / MIG.
module pvla_capture #(
    parameter integer C_PHY             = 0,
    parameter integer C_HAS_AXI         = 0,
    parameter integer C_NUM_CH          = 8,
    parameter integer C_SAMPLE_MHZ      = 200,
    parameter integer C_SAMPLE_DIV      = 1,
    parameter integer C_SAMPLE_CLK_SRC  = 0,
    parameter integer C_INPUT_PATH      = 0,
    parameter integer C_PAD_MODE        = 0,
    parameter integer C_PRETRIG_SAMPLES = 4096,
    parameter integer C_DEFAULT_POST    = 2048,
    parameter [1:0]   C_DEFAULT_SOURCE  = 2'd0
) (
    input  wire                  cap_clk,
    input  wire                  cap_rst,
    input  wire                  samp_clk,
    input  wire                  samp_rst,
    input  wire                  clk100,
    input  wire                  clk200,
    input  wire                  clk400,
    input  wire                  mmcm_locked,

    input  wire [C_NUM_CH-1:0]   probe_i,

    input  wire                  cmd_valid,
    input  wire [31:0]           cmd_data,

    inout  wire [31:0]           ft_data,
    inout  wire [3:0]            ft_be,
    input  wire                  ft_rxf,
    input  wire                  ft_txe,
    output wire                  ft_oe,
    output wire                  ft_rd,
    output wire                  ft_wr,

    output wire [31:0]           m_axis_tdata,
    output wire                  m_axis_tvalid,
    input  wire                  m_axis_tready,
    output wire                  m_axis_tlast,

    output wire                  overflow_sticky,
    output wire                  fifo_empty,
    output wire                  fifo_full,
    output wire                  tx_active,
    output wire [1:0]            source_sel,
    output wire                  armed,
    output wire                  triggered,
    output wire                  cap_done,
    output wire [31:0]           overflow_cnt,
    output wire [31:0]           drop_cnt
);

    localparam integer BURST    = 1024;
    localparam [1:0]   SRC_CTR  = 2'd0;
    localparam [1:0]   SRC_WALK = 2'd1;
    localparam [1:0]   SRC_PROBE= 2'd2;
    localparam integer CMD_ARM  = 2;
    localparam integer CMD_TRIG = 3;
    localparam integer CMD_ABRT = 4;
    localparam integer DIV      = (C_SAMPLE_DIV < 1) ? 1 : C_SAMPLE_DIV;

    (* keep = "true" *) wire unused_cfg =
        (C_SAMPLE_MHZ != 0) ^ (C_PRETRIG_SAMPLES != 0) ^ (C_DEFAULT_POST != 0)
        ^ (C_SAMPLE_CLK_SRC != 0) ^ (C_PAD_MODE != 0) ^ (mmcm_locked != 0);

    // ── command / source (sample domain) ─────────────────────────
    // C_INPUT_PATH=1 (external) forces probe pins; never mix with pattern.
    reg [1:0]  source_r;
    reg        armed_r;
    reg        trig_r;
    reg        done_r;
    reg [C_NUM_CH-1:0] probe_d;
    wire       edge0 = probe_i[0] & ~probe_d[0];
    // IOBUF 245 waits for host OUT. ALWAYS_DRIVE / STREAM still auto-run.
    wire       ft_bidir = (C_PHY == 0) && (C_PAD_MODE == 0);
    wire       auto_run = (C_HAS_AXI == 0) && !ft_bidir;
    reg        fill_cap;
    (* ASYNC_REG = "TRUE" *) reg [1:0] fill_s;
    always @(posedge samp_clk) begin
        if (samp_rst)
            fill_s <= 2'b00;
        else
            fill_s <= {fill_s[0], fill_cap};
    end
    wire fill_samp = fill_s[1];
    wire [1:0] src_eff = (C_INPUT_PATH != 0) ? SRC_PROBE : source_r;

    always @(posedge samp_clk) begin
        if (samp_rst) begin
            source_r <= C_DEFAULT_SOURCE;
            armed_r  <= auto_run;
            trig_r   <= 1'b0;
            done_r   <= 1'b0;
            probe_d  <= {C_NUM_CH{1'b0}};
        end else begin
            probe_d <= probe_i;
            if (cmd_valid) begin
                if (C_INPUT_PATH == 0)
                    source_r <= cmd_data[1:0];
                if (cmd_data[CMD_ABRT]) begin
                    armed_r <= 1'b0;
                    trig_r  <= 1'b0;
                    done_r  <= 1'b1;
                end else if (cmd_data[CMD_ARM]) begin
                    armed_r <= 1'b1;
                    trig_r  <= 1'b0;
                    done_r  <= 1'b0;
                end
                if (cmd_data[CMD_TRIG])
                    trig_r <= 1'b1;
            end else if (ft_bidir) begin
                armed_r <= fill_samp;
                if (fill_samp)
                    done_r <= 1'b0;
            end else if (armed_r && !trig_r && (src_eff == SRC_PROBE) && edge0) begin
                trig_r <= 1'b1;
            end else if (auto_run) begin
                armed_r <= 1'b1;
            end
        end
    end

    assign source_sel = src_eff;
    assign armed      = armed_r;
    assign cap_done   = done_r;

    // ── sample strobe: samp_clk / C_SAMPLE_DIV ───────────────────
    reg [3:0] div_cnt;
    wire      div_tick = (DIV == 1) || (div_cnt == DIV[3:0] - 4'd1);

    always @(posedge samp_clk) begin
        if (samp_rst || !armed_r)
            div_cnt <= 4'd0;
        else if (div_tick)
            div_cnt <= 4'd0;
        else
            div_cnt <= div_cnt + 4'd1;
    end

    wire [C_NUM_CH-1:0] int_sample;
    wire                int_valid;
    wire                ext_ce = armed_r && div_tick;
    // Declared before u_src so the wrapping counter only ticks when the
    // active packer will take the sample (no skip-4 on USB backpressure).
    wire                pack4_ready, pack8_ready, pack16_ready;
    wire                pack_ready = (C_NUM_CH == 4)  ? pack4_ready :
                                     (C_NUM_CH == 16) ? pack16_ready :
                                                        pack8_ready;

    pvla_internal_src #(
        .C_NUM_CH (C_NUM_CH)
    ) u_src (
        .clk          (samp_clk),
        .rst          (samp_rst || !armed_r),
        .ce           (ext_ce && pack_ready && (C_INPUT_PATH == 0)
                       && (src_eff != SRC_PROBE)),
        .src          (src_eff),
        .probe_i      (probe_i),
        .sample_o     (int_sample),
        .sample_valid (int_valid)
    );

    // External / BD probe: register on the divider tick (LVCMOS33 pins or canvas).
    reg [C_NUM_CH-1:0] probe_r;
    reg                probe_v;
    always @(posedge samp_clk) begin
        if (samp_rst || !armed_r) begin
            probe_r <= {C_NUM_CH{1'b0}};
            probe_v <= 1'b0;
        end else begin
            probe_v <= 1'b0;
            if (ext_ce && ((C_INPUT_PATH != 0) || (src_eff == SRC_PROBE))) begin
                probe_r <= probe_i;
                probe_v <= 1'b1;
            end
        end
    end

    wire [C_NUM_CH-1:0] sample_w = (int_valid) ? int_sample : probe_r;
    wire                sample_v = int_valid | probe_v;

    // ── three packers always live; mux by C_NUM_CH ────────────────
    // All three share samp_clk (wizard-selected MMCM BUFG 400/200/100
    // for 4/8/16) with the source and FIFO write. A separate clk200 BUFG
    // vs a second sample-clock buffer was a 2:1 valid CDC — live host
    // bytes skipped 38-3b / D2 stuck.
    (* keep = "true" *) wire unused_mmcm_clk = clk100 | clk200 | clk400;
    (* ASYNC_REG = "TRUE" *) reg [1:0] lock_s;
    always @(posedge samp_clk) lock_s <= {lock_s[0], mmcm_locked};
    wire pack_rst = samp_rst | ~lock_s[1];
    wire rst4  = pack_rst;
    wire rst8  = pack_rst;
    wire rst16 = pack_rst;

    wire [15:0] sample16;
    generate
        if (C_NUM_CH >= 16) begin : g_s16
            assign sample16 = sample_w;
        end else begin : g_spad
            assign sample16 = {{(16 - C_NUM_CH){1'b0}}, sample_w};
        end
    endgenerate

    wire        packed_ready;
    (* keep = "true" *) wire [31:0] pack4_word, pack8_word, pack16_word;
    wire        pack4_valid, pack8_valid, pack16_valid;

    (* DONT_TOUCH = "TRUE", keep_hierarchy = "yes" *)
    pvla_word_packer #(.C_NUM_CH(4)) u_pack4 (
        .clk          (samp_clk),
        .rst          (rst4),
        .arm          (armed_r && (C_NUM_CH == 4)),
        .sample_i     (sample16[3:0]),
        .sample_valid (sample_v),
        .sample_ready (pack4_ready),
        .word_o       (pack4_word),
        .word_valid   (pack4_valid),
        .word_ready   (packed_ready)
    );

    (* DONT_TOUCH = "TRUE", keep_hierarchy = "yes" *)
    pvla_word_packer #(.C_NUM_CH(8)) u_pack8 (
        .clk          (samp_clk),
        .rst          (rst8),
        .arm          (armed_r && (C_NUM_CH == 8)),
        .sample_i     (sample16[7:0]),
        .sample_valid (sample_v),
        .sample_ready (pack8_ready),
        .word_o       (pack8_word),
        .word_valid   (pack8_valid),
        .word_ready   (packed_ready)
    );

    (* DONT_TOUCH = "TRUE", keep_hierarchy = "yes" *)
    pvla_word_packer #(.C_NUM_CH(16)) u_pack16 (
        .clk          (samp_clk),
        .rst          (rst16),
        .arm          (armed_r && (C_NUM_CH == 16)),
        .sample_i     (sample16[15:0]),
        .sample_valid (sample_v),
        .sample_ready (pack16_ready),
        .word_o       (pack16_word),
        .word_valid   (pack16_valid),
        .word_ready   (packed_ready)
    );

    // Width case: one USB word from the selected packer. Others stay idle.
    // pack_ready is muxed above (gates the wrapping counter).
    reg [31:0] packed_word;
    reg        packed_valid;
    always @(*) begin
        case (C_NUM_CH)
            4: begin
                packed_word  = pack4_word;
                packed_valid = pack4_valid;
            end
            16: begin
                packed_word  = pack16_word;
                packed_valid = pack16_valid;
            end
            default: begin
                packed_word  = pack8_word;
                packed_valid = pack8_valid;
            end
        endcase
    end

    // ── 4 KiB ping-pong: 14:51 queued >= 1024, xfer always ──
    // 04806aa filled[rd_bank] && pp_valid → 0 USB. Do not pause packer.
    localparam [7:0] CMD_MAGIC = 8'h50;
    localparam [7:0] OP_ABORT  = 8'h00;
    localparam [7:0] OP_ARM    = 8'h01;
    localparam [7:0] OP_QUERY  = 8'h02;
    localparam [1:0] ST_IDLE   = 2'd0;
    localparam [1:0] ST_FILL   = 2'd1;
    localparam [1:0] ST_DUMP   = 2'd2;
    localparam [1:0] ST_STATUS = 2'd3;

    wire        full0, empty0, full1, empty1;
    wire [31:0] fifo_mid;
    wire [31:0] dump_word;
    wire        tx_ready;
    wire        push = packed_valid && !full0;
    wire        xfer = !empty0 && !full1;
    reg         dumping;
    reg [9:0]   wr_n;
    reg [9:0]   beat;
    reg [1:0]   wr_fill_tog;
    reg [1:0]   rd_done_tog;
    (* ASYNC_REG = "TRUE" *) reg [1:0] fill_c1, fill_c2;
    wire        occ_ge_1024 = (fill_c2[0] != rd_done_tog[0]);
    wire        pop         = dumping && !empty1 && tx_ready;
    wire [31:0] phy_rx_data;
    wire        phy_rx_valid;
    wire [3:0]  phy_rx_be;
    reg         ovf_r;

    assign packed_ready = !full0;

    always @(posedge samp_clk) begin
        if (samp_rst) begin
            wr_n        <= 10'd0;
            wr_fill_tog <= 2'b00;
        end else if (push) begin
            if (wr_n == 10'd1023) begin
                wr_n           <= 10'd0;
                wr_fill_tog[0] <= ~wr_fill_tog[0];
            end else
                wr_n <= wr_n + 10'd1;
        end
    end

    la_fifo36_fwft u_f0 (
        .wr_clk (samp_clk),
        .rd_clk (samp_clk),
        .rst    (samp_rst),
        .din    (packed_word),
        .wr_en  (push),
        .full   (full0),
        .dout   (fifo_mid),
        .rd_en  (xfer),
        .empty  (empty0)
    );

    la_fifo36_fwft u_f1 (
        .wr_clk (samp_clk),
        .rd_clk (cap_clk),
        .rst    (cap_rst),
        .din    (fifo_mid),
        .wr_en  (xfer),
        .full   (full1),
        .dout   (dump_word),
        .rd_en  (pop),
        .empty  (empty1)
    );

    reg  [1:0]  pkt_st;
    reg         rx_ready_r;
    reg [7:0]   pattern_r;
    reg [7:0]   pct_r;
    reg         locked_r;
    reg [15:0]  lock_idx_r;
    reg [15:0]  dump_samp_r;
    reg         dumped_r;
    reg         pending_arm;
    wire        cmp_hit;
    wire [1:0]  cmp_off;
    wire        cmd_ok = phy_rx_valid && (phy_rx_data[31:24] == CMD_MAGIC);
    wire [7:0]  cmd_op  = phy_rx_data[7:0];
    wire [7:0]  cmd_pat = phy_rx_data[15:8];
    wire [7:0]  cmd_pct = (phy_rx_data[23:16] > 8'd100) ? 8'd100
                                                        : phy_rx_data[23:16];
    wire [31:0] status_word = {
        locked_r ? lock_idx_r : 16'hFFFF,
        pattern_r,
        4'b0000,
        pending_arm,
        dumped_r,
        ovf_r,
        locked_r
    };
    wire        phy_tx_valid = dumping ? !empty1 : (ft_bidir && (pkt_st == ST_STATUS));
    wire [31:0] phy_tx_data  = dumping ? dump_word : status_word;
    wire        status_fire  = (pkt_st == ST_STATUS) && tx_ready;

    la_pattern_cmp u_cmp (
        .word     (dump_word),
        .pattern  (pattern_r),
        .hit      (cmp_hit),
        .byte_off (cmp_off)
    );

    always @(posedge cap_clk) begin
        if (cap_rst) begin
            fill_c1     <= 2'b00;
            fill_c2     <= 2'b00;
            dumping     <= 1'b0;
            beat        <= 10'd0;
            rd_done_tog <= 2'b00;
            pkt_st      <= ST_IDLE;
            rx_ready_r  <= 1'b1;
            pattern_r   <= 8'd0;
            pct_r       <= 8'd50;
            locked_r    <= 1'b0;
            lock_idx_r  <= 16'd0;
            dump_samp_r <= 16'd0;
            dumped_r    <= 1'b0;
            pending_arm <= 1'b0;
            fill_cap    <= 1'b0;
        end else begin
            fill_c1 <= wr_fill_tog;
            fill_c2 <= fill_c1;

            if (dumping && pop) begin
                if (!locked_r && cmp_hit) begin
                    locked_r   <= 1'b1;
                    lock_idx_r <= dump_samp_r + {14'd0, cmp_off};
                end
                dump_samp_r <= dump_samp_r + 16'd4;
            end

            if (!ft_bidir) begin
                rx_ready_r <= 1'b0;
                fill_cap   <= 1'b1;
                if (!dumping) begin
                    beat <= 10'd0;
                    if (occ_ge_1024)
                        dumping <= 1'b1;
                end else if (pop) begin
                    if (beat == 10'd1023) begin
                        dumping        <= 1'b0;
                        rd_done_tog[0] <= ~rd_done_tog[0];
                        beat           <= 10'd0;
                    end else
                        beat <= beat + 10'd1;
                end
            end else begin
                case (pkt_st)
                    ST_IDLE: begin
                        dumping     <= 1'b0;
                        beat        <= 10'd0;
                        rx_ready_r  <= 1'b1;
                        fill_cap    <= 1'b0;
                        pending_arm <= 1'b0;
                        if (cmd_ok && (cmd_op == OP_ARM)) begin
                            pattern_r  <= cmd_pat;
                            pct_r      <= cmd_pct;
                            rx_ready_r <= 1'b0;
                            if (dumped_r) begin
                                pending_arm <= 1'b1;
                                pkt_st      <= ST_STATUS;
                            end else begin
                                locked_r    <= 1'b0;
                                lock_idx_r  <= 16'd0;
                                dump_samp_r <= 16'd0;
                                dumped_r    <= 1'b0;
                                fill_cap    <= 1'b1;
                                pkt_st      <= ST_FILL;
                            end
                        end else if (cmd_ok && ((cmd_op == OP_QUERY) ||
                                                (cmd_op == OP_ABORT))) begin
                            if (cmd_op == OP_QUERY) begin
                                pattern_r <= cmd_pat;
                                pct_r     <= cmd_pct;
                            end else
                                dumped_r <= 1'b0;
                            rx_ready_r <= 1'b0;
                            pkt_st     <= ST_STATUS;
                        end
                    end
                    ST_FILL: begin
                        rx_ready_r <= 1'b0;
                        fill_cap   <= 1'b1;
                        dumping    <= 1'b0;
                        if (occ_ge_1024) begin
                            dumping <= 1'b1;
                            pkt_st  <= ST_DUMP;
                        end
                    end
                    ST_DUMP: begin
                        rx_ready_r <= 1'b0;
                        fill_cap   <= 1'b0;
                        if (pop) begin
                            if (beat == 10'd1023) begin
                                dumping        <= 1'b0;
                                rd_done_tog[0] <= ~rd_done_tog[0];
                                dumped_r       <= 1'b1;
                                beat           <= 10'd0;
                                rx_ready_r     <= 1'b1;
                                pkt_st         <= ST_IDLE;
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
                                fill_cap    <= 1'b1;
                                pkt_st      <= ST_FILL;
                            end else begin
                                rx_ready_r <= 1'b1;
                                pkt_st     <= ST_IDLE;
                            end
                        end
                    end
                    default: pkt_st <= ST_IDLE;
                endcase
            end
        end
    end

    wire wr_full  = full0;
    wire tx_valid = phy_tx_valid;
    wire [31:0] tx_data = phy_tx_data;
    wire tx_last  = dumping && !empty1 && (beat == 10'd1023);
    (* keep = "true" *) wire [7:0] pct_keep = pct_r;

    // Overflow: a packed word arrived while the write bank was full.
    reg [31:0] ovf_cnt_r;
    reg [31:0] drop_cnt_r;
    always @(posedge samp_clk) begin
        if (samp_rst) begin
            ovf_r      <= 1'b0;
            ovf_cnt_r  <= 32'd0;
            drop_cnt_r <= 32'd0;
        end else if (sample_v && !pack_ready) begin
            ovf_r      <= 1'b1;
            ovf_cnt_r  <= ovf_cnt_r + 32'd1;
            drop_cnt_r <= drop_cnt_r + 32'd1;
        end
    end

    assign overflow_sticky = ovf_r;
    assign overflow_cnt    = ovf_cnt_r;
    assign drop_cnt        = drop_cnt_r;
    assign fifo_empty      = empty1 && empty0;
    assign fifo_full       = wr_full;
    assign triggered       = ft_bidir ? locked_r
                                      : (trig_r || (src_eff != SRC_PROBE && armed_r));

    // ── PHY / STREAM ─────────────────────────────────────────────
    generate
        if (C_PHY == 0) begin : g_ft601
            ft601_sync_fifo #(
                .ALWAYS_DRIVE   (C_PAD_MODE),
                .TX_BURST_WORDS (BURST)
            ) u_phy (
                .ft_clk   (cap_clk),
                .rst      (cap_rst),
                .ft_data  (ft_data),
                .ft_be    (ft_be),
                .ft_rxf   (ft_rxf),
                .ft_txe   (ft_txe),
                .ft_oe    (ft_oe),
                .ft_rd    (ft_rd),
                .ft_wr    (ft_wr),
                .rx_data  (phy_rx_data),
                .rx_be    (phy_rx_be),
                .rx_valid (phy_rx_valid),
                .rx_ready (rx_ready_r),
                .tx_data  (tx_data),
                .tx_be    (4'hF),
                .tx_valid (tx_valid),
                .tx_ready (tx_ready)
            );

            assign m_axis_tdata  = 32'h0;
            assign m_axis_tvalid = 1'b0;
            assign m_axis_tlast  = 1'b0;
            assign tx_active     = dumping;
        end else begin : g_stream
            assign phy_rx_data  = 32'h0;
            assign phy_rx_be    = 4'h0;
            assign phy_rx_valid = 1'b0;

            assign ft_data = 32'bz;
            assign ft_be   = 4'bz;
            assign ft_oe   = 1'b1;
            assign ft_rd   = 1'b1;
            assign ft_wr   = 1'b1;

            assign tx_ready      = m_axis_tready;
            assign m_axis_tdata  = tx_data;
            assign m_axis_tvalid = tx_valid;
            assign m_axis_tlast  = tx_last;
            assign tx_active     = tx_valid && tx_ready;
        end
    endgenerate

    (* keep = "true" *) wire [31:0] packed_keep    = packed_word;
    (* keep = "true" *) wire [31:0] rx_data_keep   = phy_rx_data;
    (* keep = "true" *) wire [3:0]  rx_be_keep     = phy_rx_be;
    (* keep = "true" *) wire        rx_valid_keep  = phy_rx_valid;

endmodule
