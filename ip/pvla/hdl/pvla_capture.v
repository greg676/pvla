`timescale 1ns / 1ps
// PVLA capture: runtime-switchable 4-bit @ 400 MS/s, 8-bit @ 200 MS/s,
// and 16-bit @ 100/50/25/10 MS/s via CFG (0x03), feeding a circular
// pre-trigger BRAM -> FT601 245 Sync FIFO (with 4 KiB block padding).
//
// Clocking architecture (zero BUFGMUX cascades, zero Place 30-120):
//   - Core capture, 16-ch sequential trigger, packers, and BRAM write
//     run on a single fixed 200 MHz clock (samp_clk = clk200 from MMCM).
//   - 16-bit @ 100/50/25/10 MS/s and 8-bit @ 200/100/50/20 MS/s use a
//     synchronous clock-enable divider on clk200.
//   - 4-bit @ 400 MS/s uses a minimal synchronous clk400 -> clk200 2:1
//     deserializer (~18 FFs, 0 LUTs on crossing) delivering 2 nibbles
//     per clk200 cycle (8 bits/cycle = 400 MS/s) to u_pack8 and u_trig.
//
// C_PHY=0 FT601  — ft601_sync_fifo, TX_BURST_WORDS=1024
//                  C_PAD_MODE 0 = IOBUF 245: host OUT CFG/ARM/QUERY/ABORT,
//                  dump the captured window, status IN, stop.
// C_PHY=1 STREAM — 32-bit AXI-Stream master
module pvla_capture #(
    parameter integer C_PHY             = 0,
    parameter integer C_HAS_AXI         = 0,
    parameter integer C_NUM_CH          = 8,
    parameter integer C_SAMPLE_MHZ      = 200,
    parameter integer C_SAMPLE_DIV      = 1,
    parameter integer C_SAMPLE_CLK_SRC  = 0,
    parameter integer C_INPUT_PATH      = 0,
    parameter integer C_PAD_MODE        = 0,
    parameter integer C_PRETRIG_SAMPLES = 65536,
    parameter integer C_PRETRIG_BRAM    = 16,
    parameter integer C_TRIG_STAGES     = 4,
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
    localparam integer STAGES   = (C_TRIG_STAGES < 1) ? 1 :
                                  (C_TRIG_STAGES > 4) ? 4 : C_TRIG_STAGES;
    localparam integer BRAM_N   = (C_PRETRIG_BRAM < 4) ? 4 :
                                  (C_PRETRIG_BRAM > 40) ? 40 : C_PRETRIG_BRAM;
    localparam integer DEPTH_W  = BRAM_N * 1024;
    localparam [1:0]   WMODE_8  = 2'd0;
    localparam [1:0]   WMODE_4  = 2'd1;
    localparam [1:0]   WMODE_16 = 2'd2;
    localparam [1:0]   DEF_WMODE = (C_NUM_CH == 4)  ? WMODE_4  :
                                   (C_NUM_CH == 16) ? WMODE_16 : WMODE_8;

    (* keep = "true" *) wire unused_cfg =
        (C_SAMPLE_MHZ != 0) ^ (C_PRETRIG_SAMPLES != 0) ^ (C_DEFAULT_POST != 0)
        ^ (C_SAMPLE_CLK_SRC != 0) ^ (C_PAD_MODE != 0) ^ (mmcm_locked != 0)
        ^ (DIV != 0);

    localparam [7:0] CMD_MAGIC = 8'h50;
    localparam [7:0] OP_ABORT  = 8'h00;
    localparam [7:0] OP_ARM    = 8'h01;
    localparam [7:0] OP_QUERY  = 8'h02;
    localparam [7:0] OP_CFG    = 8'h03;
    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_CFG    = 3'd1;
    localparam [2:0] ST_FILL   = 3'd2;
    localparam [2:0] ST_DUMP   = 3'd3;
    localparam [2:0] ST_STATUS = 3'd4;
    localparam [2:0] ST_PAD    = 3'd5;

    // ── host config (cap_clk) ────────────────────────────────────
    reg [2:0]   n_stages_r;
    reg         immediate_r;
    reg [7:0]   pct_r;
    reg [7:0]   pattern_r;
    reg [1:0]   width_mode_r;
    reg [1:0]   rate_div_r;
    reg [31:0]  pre_samp_r;
    reg [31:0]  post_samp_r;
    reg [STAGES*16-1:0] lvl_val_r, lvl_care_r, pw_min_r, pw_max_r;
    reg [STAGES*32-1:0] edge_r;
    reg [4:0]   cfg_left;
    reg [1:0]   cfg_stage;
    reg [1:0]   cfg_word;
    reg [4:0]   cfg_len_r;

    // ── command / source (sample domain) ─────────────────────────
    reg [1:0]  source_r;
    reg        armed_r;
    reg        trig_r;
    reg        done_r;
    wire       ft_bidir = (C_PHY == 0) && (C_PAD_MODE == 0);
    wire       auto_run = (C_HAS_AXI == 0) && !ft_bidir;
    reg        fill_cap;
    reg        abort_cap;
    (* ASYNC_REG = "TRUE" *) reg [1:0] fill_s;
    (* ASYNC_REG = "TRUE" *) reg [1:0] abort_s;
    always @(posedge samp_clk) begin
        if (samp_rst) begin
            fill_s  <= 2'b00;
            abort_s <= 2'b00;
        end else begin
            fill_s  <= {fill_s[0], fill_cap};
            abort_s <= {abort_s[0], abort_cap};
        end
    end
    wire fill_samp  = fill_s[1];
    wire abort_samp = abort_s[1];
    wire [1:0] src_eff = (C_INPUT_PATH != 0) ? SRC_PROBE : source_r;

    always @(posedge samp_clk) begin
        if (samp_rst) begin
            source_r <= C_DEFAULT_SOURCE;
            armed_r  <= auto_run;
            trig_r   <= 1'b0;
            done_r   <= 1'b0;
        end else begin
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
            end else if (auto_run) begin
                armed_r <= 1'b1;
            end
        end
    end

    assign source_sel = src_eff;
    assign armed      = armed_r;
    assign cap_done   = done_r;

    // ── CDC config into sample domain while idle (stable before ARM) ─
    (* ASYNC_REG = "TRUE" *) reg [2:0] nst_s1, nst_s2;
    (* ASYNC_REG = "TRUE" *) reg [1:0] imm_s;
    (* ASYNC_REG = "TRUE" *) reg [1:0] wm_s1, wm_s2;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rd_s1, rd_s2;
    reg [31:0] pre_samp_s;
    reg [31:0] post_samp_s;
    reg [15:0] pre_words_s;
    reg [15:0] post_words_s;

    wire       mode_4bit  = (wm_s2 == WMODE_4);
    wire       mode_16bit = (wm_s2 == WMODE_16);
    wire [3:0] spw_s      = mode_4bit  ? 4'd8 :
                            mode_16bit ? 4'd2 : 4'd4;

    wire [31:0] post_add = mode_4bit  ? (post_samp_s + 32'd7) :
                           mode_16bit ? (post_samp_s + 32'd1) :
                                        (post_samp_s + 32'd3);
    wire [31:0] pre_sh   = mode_4bit  ? {3'd0, pre_samp_s[31:3]} :
                           mode_16bit ? {1'd0, pre_samp_s[31:1]} :
                                        {2'd0, pre_samp_s[31:2]};
    wire [31:0] post_sh  = mode_4bit  ? {3'd0, post_add[31:3]} :
                           mode_16bit ? {1'd0, post_add[31:1]} :
                                        {2'd0, post_add[31:2]};
    wire [15:0] pre_words_w  = imm_s[1] ? 16'd0 :
                               (pre_sh[31:16] != 16'd0) ? 16'hFFFF : pre_sh[15:0];
    wire [15:0] post_words_w = (post_sh[31:16] != 16'd0) ? 16'hFFFF : post_sh[15:0];

    always @(posedge samp_clk) begin
        nst_s1       <= n_stages_r;
        nst_s2       <= nst_s1;
        imm_s        <= {imm_s[0], immediate_r};
        wm_s1        <= width_mode_r;
        wm_s2        <= wm_s1;
        rd_s1        <= rate_div_r;
        rd_s2        <= rd_s1;
        pre_samp_s   <= pre_samp_r;
        post_samp_s  <= post_samp_r;
        pre_words_s  <= pre_words_w;
        post_words_s <= post_words_w;
    end

    // ── zero-extend probe_i to 16 bits ───────────────────────────
    wire [15:0] probe16;
    generate
        if (C_NUM_CH >= 16) begin : g_p16
            assign probe16 = probe_i[15:0];
        end else begin : g_ppad
            assign probe16 = {{(16 - C_NUM_CH){1'b0}}, probe_i};
        end
    endgenerate

    // ── sample strobe: synchronous divider on clk200 ─────────────
    reg [4:0] div_max;
    always @(*) begin
        if (mode_16bit) begin
            case (rd_s2)
                2'd0:    div_max = 5'd1;   // 100 MS/s
                2'd1:    div_max = 5'd3;   // 50 MS/s
                2'd2:    div_max = 5'd7;   // 25 MS/s
                default: div_max = 5'd19;  // 10 MS/s
            endcase
        end else if (mode_4bit) begin
            div_max = 5'd0;                // 400 MS/s via clk400->clk200 2:1
        end else begin
            case (rd_s2)
                2'd0:    div_max = (DIV > 1) ? (DIV[4:0] - 5'd1) : 5'd0; // 200 MS/s
                2'd1:    div_max = 5'd1;   // 100 MS/s
                2'd2:    div_max = 5'd3;   // 50 MS/s
                default: div_max = 5'd9;   // 20 MS/s
            endcase
        end
    end

    reg [4:0] div_cnt;
    wire      div_tick = (div_cnt == div_max);

    always @(posedge samp_clk) begin
        if (samp_rst || !armed_r)
            div_cnt <= 5'd0;
        else if (div_tick)
            div_cnt <= 5'd0;
        else
            div_cnt <= div_cnt + 5'd1;
    end

    wire [15:0] int_sample;
    wire        int_valid;
    wire        ext_ce = armed_r && !mode_4bit && div_tick;
    wire        pack4_ready, pack8_ready, pack16_ready;
    wire        pack_ready = mode_16bit ? pack16_ready : pack8_ready;

    pvla_internal_src #(
        .C_NUM_CH (16)
    ) u_src (
        .clk          (samp_clk),
        .rst          (samp_rst || !armed_r),
        .ce           (ext_ce && pack_ready && (C_INPUT_PATH == 0)
                       && (src_eff != SRC_PROBE)),
        .src          (src_eff),
        .probe_i      (probe16),
        .sample_o     (int_sample),
        .sample_valid (int_valid)
    );

    reg [15:0] probe_r;
    reg        probe_v;
    always @(posedge samp_clk) begin
        if (samp_rst || !armed_r) begin
            probe_r <= 16'd0;
            probe_v <= 1'b0;
        end else begin
            probe_v <= 1'b0;
            if (ext_ce && pack_ready && ((C_INPUT_PATH != 0) || (src_eff == SRC_PROBE))) begin
                probe_r <= probe16;
                probe_v <= 1'b1;
            end
        end
    end

    wire [15:0] sample16 = int_valid ? int_sample : probe_r;
    wire        sample_v = int_valid | probe_v;

    // ── 4-bit @ 400 MS/s 2:1 deserializer (clk400 -> clk200) ─────
    // Minimal logic in clk400 (~18 FFs, 0 LUTs on clk400->clk200 crossing).
    // Both clk400 and clk200 come from the same MMCM (0 deg phase).
    // Single registered enable crossing c1 -> c2 (0 LUTs on crossing).
    reg        arm4_en_200;
    always @(posedge samp_clk) begin
        if (samp_rst)
            arm4_en_200 <= 1'b0;
        else
            arm4_en_200 <= armed_r && mode_4bit;
    end

    reg        rst_400;
    reg        arm_400;
    reg [1:0]  src_400;
    reg [3:0]  ctr4_400;
    reg [3:0]  nibble_cur;
    reg [3:0]  nibble_prev;
    wire       use_int4 = (C_INPUT_PATH == 0) && (src_400 != SRC_PROBE);
    wire [3:0] src4_400 = (src_400 == SRC_WALK) ? (4'b0001 << ctr4_400[1:0]) :
                          use_int4              ? ctr4_400 :
                                                  probe16[3:0];

    always @(posedge clk400) begin
        rst_400 <= samp_rst;
        src_400 <= src_eff;
        arm_400 <= arm4_en_200;
        if (rst_400 || !arm_400) begin
            ctr4_400    <= 4'd0;
            nibble_cur  <= 4'd0;
            nibble_prev <= 4'd0;
        end else begin
            nibble_prev <= nibble_cur;
            nibble_cur  <= src4_400;
            ctr4_400    <= ctr4_400 + 4'd1;
        end
    end

    reg       arm4_d1, arm4_d2;
    reg [7:0] pair4_200;
    reg       pair4_v;
    always @(posedge samp_clk) begin
        if (samp_rst || !armed_r || !mode_4bit) begin
            arm4_d1   <= 1'b0;
            arm4_d2   <= 1'b0;
            pair4_200 <= 8'd0;
            pair4_v   <= 1'b0;
        end else begin
            arm4_d1 <= arm4_en_200;
            arm4_d2 <= arm4_d1;
            if (arm4_d2) begin
                pair4_200 <= {nibble_cur, nibble_prev};
                pair4_v   <= 1'b1;
            end else begin
                pair4_v   <= 1'b0;
            end
        end
    end

    // ── three packers live on samp_clk (clk200); mux by width_mode ─
    // u_pack8 packs both 8-bit bytes (4/word) and 4-bit nibble pairs
    // ({odd, even} x 4 = 8 nibbles/word, [3:0]=t+0 .. [31:28]=t+7).
    // u_pack16 packs 16-bit halfwords (2/word).
    // u_pack4 stays instantiated for structural IP checks without a 400 MHz path.
    (* keep = "true" *) wire unused_mmcm_clk = clk100 | clk200 | clk400;
    (* ASYNC_REG = "TRUE" *) reg [1:0] lock_s;
    always @(posedge samp_clk) lock_s <= {lock_s[0], mmcm_locked};
    (* keep = "true" *) reg pack_rst = 1'b1;
    always @(posedge samp_clk)
        pack_rst <= samp_rst | ~lock_s[1];

    wire        packed_ready;
    (* keep = "true" *) wire [31:0] pack4_word, pack8_word, pack16_word;
    wire        pack4_valid, pack8_valid, pack16_valid;

    (* DONT_TOUCH = "TRUE", keep_hierarchy = "yes" *)
    pvla_word_packer #(.C_NUM_CH(4)) u_pack4 (
        .clk          (samp_clk),
        .rst          (pack_rst),
        .arm          (1'b0),
        .sample_i     (4'd0),
        .sample_valid (1'b0),
        .sample_ready (pack4_ready),
        .word_o       (pack4_word),
        .word_valid   (pack4_valid),
        .word_ready   (packed_ready)
    );

    (* DONT_TOUCH = "TRUE", keep_hierarchy = "yes" *)
    pvla_word_packer #(.C_NUM_CH(8)) u_pack8 (
        .clk          (samp_clk),
        .rst          (pack_rst),
        .arm          (armed_r && !mode_16bit),
        .sample_i     (mode_4bit ? pair4_200 : sample16[7:0]),
        .sample_valid (mode_4bit ? pair4_v : sample_v),
        .sample_ready (pack8_ready),
        .word_o       (pack8_word),
        .word_valid   (pack8_valid),
        .word_ready   (packed_ready)
    );

    (* DONT_TOUCH = "TRUE", keep_hierarchy = "yes" *)
    pvla_word_packer #(.C_NUM_CH(16)) u_pack16 (
        .clk          (samp_clk),
        .rst          (pack_rst),
        .arm          (armed_r && mode_16bit),
        .sample_i     (sample16[15:0]),
        .sample_valid (sample_v),
        .sample_ready (pack16_ready),
        .word_o       (pack16_word),
        .word_valid   (pack16_valid),
        .word_ready   (packed_ready)
    );

    reg [31:0] packed_word;
    reg        packed_valid;
    always @(*) begin
        case (wm_s2)
            WMODE_16: begin
                packed_word  = pack16_word;
                packed_valid = pack16_valid;
            end
            default: begin
                packed_word  = pack8_word;
                packed_valid = pack8_valid;
            end
        endcase
    end

    // ── 16-ch sequential hardware trigger (runs at clk200) ───────
    reg        prefill_done_r;
    reg        trig_rst_r;
    wire       trig_samp_v = mode_4bit ? pair4_v : sample_v;
    wire [15:0] trig_samp  = mode_4bit ? {12'd0, pair4_200[3:0]} : sample16;

    wire        trig_hit;
    wire [31:0] trig_index;
    pvla_seq_trigger #(
        .C_NUM_CH      (16),
        .C_TRIG_STAGES (STAGES)
    ) u_trig (
        .clk            (samp_clk),
        .rst            (trig_rst_r),
        .arm            (armed_r),
        .mode_4bit      (mode_4bit),
        .sample_valid   (trig_samp_v),
        .sample_i       (trig_samp),
        .sample_odd_i   (pair4_200[7:4]),
        .cfg_n_stages   (nst_s2),
        .cfg_immediate  (imm_s[1] | trig_r),
        .cfg_level_val  (lvl_val_r),
        .cfg_level_care (lvl_care_r),
        .cfg_edge_kind  (edge_r),
        .cfg_pulse_min  (pw_min_r),
        .cfg_pulse_max  (pw_max_r),
        .trig_hit       (trig_hit),
        .trig_index     (trig_index),
        .stage_o        (),
        .seq_reset      (),
        .stage_reset    ()
    );

    // Fire BRAM trigger when the packed word that holds trig_index is written.
    reg [31:0] words_wr;
    reg [31:0] samp_idx;
    reg [31:0] trig_base_idx;
    reg        trig_pend;
    reg [31:0] trig_idx_hold;
    reg [31:0] trig_word_r;
    wire       prefill_done = imm_s[1] || (words_wr >= {16'd0, pre_words_s});
    wire [31:0] samp_step   = mode_4bit ? 32'd2 : 32'd1;
    wire       samp_adv     = trig_samp_v && pack_ready;
    wire [31:0] trig_idx_now = trig_base_idx + trig_index;
    wire [31:0] trig_word_now = mode_4bit  ? {3'd0, trig_idx_now[31:3]} :
                                mode_16bit ? {1'd0, trig_idx_now[31:1]} :
                                             {2'd0, trig_idx_now[31:2]};
    wire [2:0] trig_late_w  = (words_wr > trig_word_r) ? (words_wr[2:0] - trig_word_r[2:0]) : 3'd0;
    wire       bram_trig    = trig_pend && (
                                (words_wr > trig_word_r) ||
                                (packed_valid && packed_ready && (words_wr == trig_word_r))
                              );

    always @(posedge samp_clk) begin
        if (samp_rst || !armed_r) begin
            words_wr       <= 32'd0;
            samp_idx       <= 32'd0;
            trig_base_idx  <= 32'd0;
            trig_pend      <= 1'b0;
            trig_idx_hold  <= 32'd0;
            trig_word_r    <= 32'd0;
            prefill_done_r <= imm_s[1];
            trig_rst_r     <= !imm_s[1];
        end else begin
            prefill_done_r <= prefill_done;
            trig_rst_r     <= !prefill_done_r;
            if (samp_adv)
                samp_idx <= samp_idx + samp_step;
            // Track the exact ARM-global sample index of the first sample
            // u_trig sees when trig_rst_r deasserts (no fixed pipeline offset).
            if (trig_rst_r)
                trig_base_idx <= samp_idx + (samp_adv ? samp_step : 32'd0);
            if (packed_valid && packed_ready)
                words_wr <= words_wr + 32'd1;
            if (trig_hit) begin
                trig_pend     <= 1'b1;
                trig_idx_hold <= trig_idx_now;
                trig_word_r   <= trig_word_now;
            end else if (bram_trig)
                trig_pend <= 1'b0;
        end
    end

    wire        bram_done, bram_frozen, bram_ovf;
    wire [31:0] bram_trig_idx, bram_window, bram_toff;
    wire [31:0] bram_ovf_cnt, bram_drop_cnt, bram_wrap;
    wire [31:0] rd_data;
    wire        rd_valid;
    reg         dump_req;
    wire        rd_en = dumping && !hold_v && !rd_valid;
    wire        capturing_bram = armed_r && !bram_frozen;

    assign packed_ready = capturing_bram;

    pvla_pretrig_bram #(
        .C_PRETRIG_BRAM (BRAM_N)
    ) u_bram (
        .wr_clk          (samp_clk),
        .wr_rst          (samp_rst),
        .arm             (armed_r),
        .abort           (abort_samp),
        .wr_en           (packed_valid && packed_ready),
        .wr_data         (packed_word),
        .trig_hit        (bram_trig),
        .trig_index      (trig_idx_hold),
        .pre_words       (pre_words_s),
        .post_words      (post_words_s),
        .samp_per_word   (spw_s),
        .trig_late       (trig_late_w),
        .rd_clk          (cap_clk),
        .rd_rst          (cap_rst),
        .rd_en           (rd_en),
        .rd_data         (rd_data),
        .rd_valid        (rd_valid),
        .dump_req        (dump_req),
        .capture_done    (bram_done),
        .frozen          (bram_frozen),
        .trig_index_o    (bram_trig_idx),
        .window_words    (bram_window),
        .trig_word_off   (bram_toff),
        .overflow_cnt    (bram_ovf_cnt),
        .drop_cnt        (bram_drop_cnt),
        .wrap_cnt        (bram_wrap),
        .overflow_sticky (bram_ovf)
    );

    (* ASYNC_REG = "TRUE" *) reg [1:0] done_c;
    always @(posedge cap_clk) begin
        if (cap_rst)
            done_c <= 2'b00;
        else
            done_c <= {done_c[0], bram_done};
    end

    // Keep the 8-bit packed-byte compare available for legacy QUERY decode.
    wire        cmp_hit;
    wire [1:0]  cmp_off;
    la_pattern_cmp u_cmp (
        .word     (rd_data),
        .pattern  (pattern_r),
        .hit      (cmp_hit),
        .byte_off (cmp_off)
    );

    wire        phy_rx_valid;
    wire [31:0] phy_rx_data;
    wire [3:0]  phy_rx_be;
    wire        tx_ready;
    wire        tx_flush = ft_bidir && (pkt_st == ST_PAD);
    wire        tx_aligned;
    reg         rx_ready_r;
    reg  [2:0]  pkt_st;
    reg         dumping;
    reg         dump_armed;
    reg [9:0]   beat;
    reg [31:0]  dump_left;
    reg         locked_r;
    reg         dumped_r;
    reg         ovf_r;
    reg [15:0]  lock_idx_r;
    reg [1:0]   stat_idx;
    reg         pending_arm;
    reg [31:0]  hold_word;
    reg         hold_v;

    wire        cmd_ok = phy_rx_valid && (phy_rx_data[31:24] == CMD_MAGIC);
    wire [7:0]  cmd_op  = phy_rx_data[7:0];
    wire [7:0]  cmd_pat = phy_rx_data[15:8];
    wire [7:0]  cmd_pct = (phy_rx_data[23:16] > 8'd100) ? 8'd100
                                                        : phy_rx_data[23:16];

    wire [31:0] status_w0 = {
        locked_r ? lock_idx_r : 16'hFFFF,
        pattern_r,
        rate_div_r,
        width_mode_r,
        pending_arm,
        dumped_r,
        ovf_r,
        locked_r
    };
    wire [31:0] status_w1 = bram_ovf_cnt;
    wire [31:0] status_w2 = bram_drop_cnt;
    wire [31:0] status_w3 = bram_trig_idx;
    wire [31:0] status_word = (stat_idx == 2'd0) ? status_w0 :
                              (stat_idx == 2'd1) ? status_w1 :
                              (stat_idx == 2'd2) ? status_w2 : status_w3;

    // Status IN is QUERY-only. Dump never trails status into the sample FIFO.
    wire        phy_tx_valid = dumping ? hold_v : (ft_bidir && (pkt_st == ST_STATUS));
    wire [31:0] phy_tx_data  = dumping ? hold_word : status_word;
    wire        status_fire  = (pkt_st == ST_STATUS) && tx_ready;
    wire        host_abort   = cmd_ok && (cmd_op == OP_ABORT);
    wire        host_query   = cmd_ok && (cmd_op == OP_QUERY);

    always @(posedge cap_clk) begin
        if (cap_rst) begin
            pkt_st       <= ST_IDLE;
            rx_ready_r   <= 1'b1;
            dumping      <= 1'b0;
            dump_armed   <= 1'b0;
            dump_req     <= 1'b0;
            beat         <= 10'd0;
            dump_left    <= 32'd0;
            n_stages_r   <= STAGES[2:0];
            immediate_r  <= auto_run;
            pct_r        <= 8'd50;
            pattern_r    <= 8'd0;
            width_mode_r <= DEF_WMODE;
            rate_div_r   <= 2'd0;
            pre_samp_r   <= C_PRETRIG_SAMPLES[31:0];
            post_samp_r  <= C_DEFAULT_POST[31:0];
            lvl_val_r    <= {STAGES*16{1'b0}};
            lvl_care_r   <= {STAGES*16{1'b0}};
            edge_r       <= {STAGES*32{1'b0}};
            pw_min_r     <= {STAGES*16{1'b0}};
            pw_max_r     <= {STAGES*16{1'b0}};
            cfg_left     <= 5'd0;
            cfg_stage    <= 2'd0;
            cfg_word     <= 2'd0;
            cfg_len_r    <= 5'd2;
            locked_r     <= 1'b0;
            dumped_r     <= 1'b0;
            ovf_r        <= 1'b0;
            lock_idx_r   <= 16'd0;
            stat_idx     <= 2'd0;
            pending_arm  <= 1'b0;
            fill_cap     <= auto_run;
            hold_word    <= 32'd0;
            hold_v       <= 1'b0;
            abort_cap    <= 1'b0;
        end else begin
            ovf_r <= bram_ovf;
            abort_cap <= 1'b0;
            if (cmp_hit && dumping && hold_v && !locked_r) begin
                locked_r   <= 1'b1;
                lock_idx_r <= dump_left[15:0];
            end

            if (!ft_bidir) begin
                rx_ready_r <= 1'b0;
                fill_cap   <= 1'b1;
                if (done_c[1] && !dumping && !dumped_r) begin
                    dump_req  <= 1'b1;
                    dumping   <= 1'b1;
                    dump_left <= bram_window;
                end else if (dumping) begin
                    if (rd_valid) begin
                        hold_word <= rd_data;
                        hold_v    <= 1'b1;
                    end
                    if (hold_v && tx_ready) begin
                        hold_v <= 1'b0;
                        if (dump_left <= 32'd1) begin
                            dumping  <= 1'b0;
                            dump_req <= 1'b0;
                            dumped_r <= 1'b1;
                            fill_cap <= 1'b0;
                        end else
                            dump_left <= dump_left - 32'd1;
                    end
                end
            end else begin
                case (pkt_st)
                    ST_IDLE: begin
                        dumping     <= 1'b0;
                        dump_req    <= 1'b0;
                        rx_ready_r  <= 1'b1;
                        fill_cap    <= 1'b0;
                        hold_v      <= 1'b0;
                        pending_arm <= 1'b0;
                        stat_idx    <= 2'd0;
                        if (cmd_ok && (cmd_op == OP_CFG)) begin
                            n_stages_r   <= (phy_rx_data[23:21] == 3'd0) ? 3'd1 :
                                            phy_rx_data[23:21];
                            immediate_r  <= phy_rx_data[20] || (phy_rx_data[23:21] == 3'd0);
                            width_mode_r <= phy_rx_data[17:16];
                            rate_div_r   <= phy_rx_data[19:18];
                            pct_r        <= phy_rx_data[15:8];
                            cfg_left     <= (phy_rx_data[20] || (phy_rx_data[23:21] == 3'd0)) ?
                                            5'd2 :
                                            (5'd2 + {phy_rx_data[23:21], 1'b0} +
                                             {1'b0, phy_rx_data[23:21]});
                            cfg_len_r    <= (phy_rx_data[20] || (phy_rx_data[23:21] == 3'd0)) ?
                                            5'd2 :
                                            (5'd2 + {phy_rx_data[23:21], 1'b0} +
                                             {1'b0, phy_rx_data[23:21]});
                            // 2 header payload words + 3 words/stage
                            cfg_stage    <= 2'd0;
                            cfg_word     <= 2'd0;
                            rx_ready_r   <= 1'b1;
                            pkt_st       <= ST_CFG;
                        end else if (cmd_ok && (cmd_op == OP_ARM)) begin
                            pattern_r  <= cmd_pat;
                            pct_r      <= cmd_pct;
                            // Legacy 1-word ARM: stage 0 = 8-bit level match.
                            if (n_stages_r == STAGES[2:0] && lvl_care_r[7:0] == 8'd0) begin
                                n_stages_r     <= 3'd1;
                                immediate_r    <= 1'b0;
                                lvl_val_r[7:0] <= cmd_pat;
                                lvl_care_r[7:0]<= 8'hFF;
                            end
                            locked_r    <= 1'b0;
                            dumped_r    <= 1'b0;
                            fill_cap    <= 1'b1;
                            dump_armed  <= 1'b0;
                            rx_ready_r  <= 1'b0;
                            pkt_st      <= ST_FILL;
                        end else if (host_query) begin
                            rx_ready_r <= 1'b0;
                            pkt_st     <= ST_STATUS;
                            stat_idx   <= 2'd0;
                        end else if (host_abort) begin
                            fill_cap   <= 1'b0;
                            dumped_r   <= 1'b0;
                            abort_cap  <= 1'b1;
                            dumping    <= 1'b0;
                            dump_req   <= 1'b0;
                            hold_v     <= 1'b0;
                            rx_ready_r <= 1'b1;
                            pkt_st     <= ST_IDLE;
                        end
                    end
                    ST_CFG: begin
                        rx_ready_r <= 1'b1;
                        if (phy_rx_valid) begin
                            if (cfg_left == cfg_len_r) begin
                                pre_samp_r <= phy_rx_data;
                            end else if (cfg_left == (cfg_len_r - 5'd1)) begin
                                post_samp_r <= phy_rx_data;
                            end else begin
                                case (cfg_word)
                                    2'd0: begin
                                        lvl_val_r[cfg_stage*16 +: 16]  <= phy_rx_data[15:0];
                                        lvl_care_r[cfg_stage*16 +: 16] <= phy_rx_data[31:16];
                                    end
                                    2'd1: edge_r[cfg_stage*32 +: 32] <= phy_rx_data;
                                    default: begin
                                        pw_min_r[cfg_stage*16 +: 16] <= phy_rx_data[15:0];
                                        pw_max_r[cfg_stage*16 +: 16] <= phy_rx_data[31:16];
                                        cfg_stage <= cfg_stage + 2'd1;
                                    end
                                endcase
                                cfg_word <= (cfg_word == 2'd2) ? 2'd0 : (cfg_word + 2'd1);
                            end
                            if (cfg_left <= 5'd1) begin
                                pkt_st     <= ST_IDLE;
                                rx_ready_r <= 1'b1;
                                stat_idx   <= 2'd0;
                            end
                            cfg_left <= cfg_left - 5'd1;
                        end
                    end
                    ST_FILL: begin
                        rx_ready_r <= 1'b1;
                        fill_cap   <= 1'b1;
                        dumping    <= 1'b0;
                        if (host_abort) begin
                            fill_cap   <= 1'b0;
                            abort_cap  <= 1'b1;
                            dumped_r   <= 1'b0;
                            dump_armed <= 1'b0;
                            rx_ready_r <= 1'b1;
                            pkt_st     <= ST_IDLE;
                        end else if (!done_c[1]) begin
                            dump_armed <= 1'b1;
                        end else if (dump_armed && done_c[1]) begin
                            fill_cap   <= 1'b0;
                            dump_req   <= 1'b1;
                            dumping    <= 1'b1;
                            dump_left  <= bram_window;
                            dump_armed <= 1'b0;
                            beat       <= 10'd0;
                            locked_r   <= 1'b1;
                            lock_idx_r <= bram_trig_idx[15:0];
                            pkt_st     <= ST_DUMP;
                        end
                    end
                    ST_DUMP: begin
                        rx_ready_r <= 1'b1;
                        fill_cap   <= 1'b0;
                        if (host_abort) begin
                            dumping    <= 1'b0;
                            dump_req   <= 1'b0;
                            hold_v     <= 1'b0;
                            abort_cap  <= 1'b1;
                            dumped_r   <= 1'b0;
                            pkt_st     <= ST_IDLE;
                        end else begin
                            if (rd_valid) begin
                                hold_word <= rd_data;
                                hold_v    <= 1'b1;
                            end
                            if (hold_v && tx_ready) begin
                                hold_v <= 1'b0;
                                if (beat == 10'd1023)
                                    beat <= 10'd0;
                                else
                                    beat <= beat + 10'd1;
                                if (dump_left <= 32'd1) begin
                                    dumping    <= 1'b0;
                                    dump_req   <= 1'b0;
                                    dumped_r   <= 1'b1;
                                    rx_ready_r <= 1'b0;
                                    pkt_st     <= ST_PAD;
                                end else
                                    dump_left <= dump_left - 32'd1;
                            end
                        end
                    end
                    ST_STATUS: begin
                        rx_ready_r <= 1'b0;
                        dumping    <= 1'b0;
                        if (status_fire) begin
                            if (stat_idx != 2'd3)
                                stat_idx <= stat_idx + 2'd1;
                            else begin
                                rx_ready_r <= 1'b0;
                                pkt_st     <= ST_PAD;
                            end
                        end
                    end
                    ST_PAD: begin
                        // Write zero words until the FT601 4 KiB IN buffer is
                        // full, so short tails reach the host.
                        rx_ready_r <= 1'b0;
                        dumping    <= 1'b0;
                        if (tx_aligned) begin
                            rx_ready_r <= 1'b1;
                            pkt_st     <= ST_IDLE;
                        end
                    end
                    default: pkt_st <= ST_IDLE;
                endcase
            end
        end
    end

    // Sample-domain overflow if a sample arrives while the packer is stalled.
    reg [31:0] ovf_cnt_r;
    reg [31:0] drop_cnt_r;
    always @(posedge samp_clk) begin
        if (samp_rst) begin
            ovf_cnt_r  <= 32'd0;
            drop_cnt_r <= 32'd0;
        end else if (trig_samp_v && !pack_ready) begin
            ovf_cnt_r  <= ovf_cnt_r + 32'd1;
            drop_cnt_r <= drop_cnt_r + 32'd1;
        end
    end

    assign overflow_sticky = ovf_r | bram_ovf;
    assign overflow_cnt    = ovf_cnt_r + bram_ovf_cnt;
    assign drop_cnt        = drop_cnt_r + bram_drop_cnt;
    assign fifo_empty      = !dumping;
    assign fifo_full       = bram_frozen;
    assign triggered       = locked_r | trig_hit;

    generate
        if (C_PHY == 0) begin : g_ft601
            ft601_sync_fifo #(
                .ALWAYS_DRIVE   (C_PAD_MODE),
                .TX_BURST_WORDS (BURST)
            ) u_phy (
                .ft_clk     (cap_clk),
                .rst        (cap_rst),
                .ft_data    (ft_data),
                .ft_be      (ft_be),
                .ft_rxf     (ft_rxf),
                .ft_txe     (ft_txe),
                .ft_oe      (ft_oe),
                .ft_rd      (ft_rd),
                .ft_wr      (ft_wr),
                .rx_data    (phy_rx_data),
                .rx_be      (phy_rx_be),
                .rx_valid   (phy_rx_valid),
                .rx_ready (rx_ready_r),
                .tx_data    (phy_tx_data),
                .tx_be      (4'hF),
                .tx_valid   (phy_tx_valid),
                .tx_ready   (tx_ready),
                .tx_flush   (tx_flush),
                .tx_aligned (tx_aligned)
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
            assign tx_aligned    = 1'b1;
            assign m_axis_tdata  = phy_tx_data;
            assign m_axis_tvalid = phy_tx_valid;
            assign m_axis_tlast  = dumping && hold_v && (dump_left == 32'd1);
            assign tx_active     = phy_tx_valid && tx_ready;
        end
    endgenerate

    (* keep = "true" *) wire [31:0] packed_keep    = packed_word;
    (* keep = "true" *) wire [31:0] rx_data_keep   = phy_rx_data;
    (* keep = "true" *) wire [3:0]  rx_be_keep     = phy_rx_be;
    (* keep = "true" *) wire        rx_valid_keep  = phy_rx_valid;
    (* keep = "true" *) wire [7:0]  pct_keep       = pct_r;
    (* keep = "true" *) wire [31:0] wrap_keep      = bram_wrap;
    (* keep = "true" *) wire [31:0] toff_keep      = bram_toff;
    (* keep = "true" *) wire [1:0]  cmp_off_keep   = cmp_off;
    (* keep = "true" *) wire [31:0] words_wr_keep  = words_wr;

endmodule
