`timescale 1ns / 1ps
// Circular pre-trigger BRAM. Pure block RAM, no DDR3/MIG.
//
// C_PRETRIG_BRAM RAMB36 (4–40, default 16) × 1024 × 32-bit packed words
// = 64 KiB at the default, well above 16k samples at 4/8/16 packing.
//
// Write while capturing. After trigger, keep C_POST words, then freeze.
// Dump walks the captured window from (trig_addr - pre_words) with wrap.
// Freeze math is pipelined across three cycles so the 200 MHz path
// filled -> start_addr_r / window_words stays short. Dump latency of a
// few cycles is fine. A new ARM after freeze restarts capture.
module pvla_pretrig_bram #(
    parameter integer C_PRETRIG_BRAM = 16,
    parameter integer C_DEPTH_WORDS  = 0
) (
    input  wire        wr_clk,
    input  wire        wr_rst,
    input  wire        arm,
    input  wire        abort,
    input  wire        wr_en,
    input  wire [31:0] wr_data,
    input  wire        trig_hit,
    input  wire [31:0] trig_index,
    input  wire [15:0] pre_words,
    input  wire [15:0] post_words,
    input  wire [3:0]  samp_per_word,
    input  wire [2:0]  trig_late,

    input  wire        rd_clk,
    input  wire        rd_rst,
    input  wire        rd_en,
    output reg  [31:0] rd_data,
    output wire        rd_valid,
    input  wire        dump_req,

    output wire        capture_done,
    output wire        frozen,
    output reg  [31:0] trig_index_o,
    output reg  [31:0] window_words,
    output reg  [31:0] trig_word_off,
    output reg  [31:0] overflow_cnt,
    output reg  [31:0] drop_cnt,
    output reg  [31:0] wrap_cnt,
    output wire        overflow_sticky
);

    localparam integer BRAM_N = (C_PRETRIG_BRAM < 4)  ? 4 :
                                (C_PRETRIG_BRAM > 40) ? 40 : C_PRETRIG_BRAM;
    localparam integer DEPTH  = (C_DEPTH_WORDS > 0) ? C_DEPTH_WORDS
                                                    : (BRAM_N * 1024);
    localparam integer AW     = $clog2(DEPTH);

    (* ram_style = "block" *) reg [31:0] mem [0:DEPTH-1];

    reg [AW-1:0] wr_ptr;
    reg [AW:0]   filled;
    reg          capturing;
    reg          post_run;
    reg [15:0]   post_left;
    reg          frozen_r;
    reg          done_r;
    reg [AW-1:0] trig_addr;
    reg [15:0]   pre_use;
    reg [15:0]   post_use;
    reg          ovf_r;
    reg [AW-1:0] start_addr_r;
    reg          arm_d;
    reg [1:0]    frz_st;
    reg [AW:0]   filled_s;
    reg [15:0]   pre_clamp_s;
    reg [AW-1:0] trig_addr_s;
    reg [AW-1:0] wr_ptr_s;
    reg [2:0]    late_s;
    reg          wr_en_s;
    reg [31:0]   trig_index_s;
    reg [2:0]    trig_lane_s;
    reg [AW:0]   pre_calc;
    reg [AW:0]   wrap_tmp;

    wire [15:0] pre_clamp  = pre_words;
    wire [15:0] post_clamp = post_words;
    wire        full       = (filled == DEPTH[AW:0]);
    wire [AW:0] filled_n   = (wr_en && !full) ? (filled + 1'b1) : filled;
    wire        arm_rise   = arm && !arm_d;

    assign frozen          = frozen_r;
    assign capture_done    = done_r;
    assign overflow_sticky = ovf_r;

    wire [3:0] spw = (samp_per_word == 4'd0) ? 4'd4 : samp_per_word;
`ifdef ICARUS
    wire [2:0] late_eff = (^trig_late === 1'bx) ? 3'd0 : trig_late;
`else
    wire [2:0] late_eff = trig_late;
`endif

    always @(posedge wr_clk) begin
        if (wr_rst || abort) begin
            wr_ptr        <= {AW{1'b0}};
            filled        <= {(AW+1){1'b0}};
            capturing     <= 1'b0;
            post_run      <= 1'b0;
            post_left     <= 16'd0;
            frozen_r      <= 1'b0;
            done_r        <= 1'b0;
            trig_addr     <= {AW{1'b0}};
            pre_use       <= 16'd0;
            post_use      <= 16'd0;
            start_addr_r  <= {AW{1'b0}};
            trig_index_o  <= 32'd0;
            window_words  <= 32'd0;
            trig_word_off <= 32'd0;
            overflow_cnt  <= 32'd0;
            drop_cnt      <= 32'd0;
            wrap_cnt      <= 32'd0;
            ovf_r         <= 1'b0;
            arm_d         <= 1'b0;
            frz_st        <= 2'd0;
            filled_s      <= {(AW+1){1'b0}};
            pre_clamp_s   <= 16'd0;
            trig_addr_s   <= {AW{1'b0}};
            wr_ptr_s      <= {AW{1'b0}};
            late_s        <= 3'd0;
            wr_en_s       <= 1'b0;
            trig_index_s  <= 32'd0;
            trig_lane_s   <= 3'd0;
            pre_calc      <= {(AW+1){1'b0}};
            wrap_tmp      <= {(AW+1){1'b0}};
        end else begin
            arm_d <= arm;
            if (arm_rise) begin
                capturing    <= 1'b1;
                frozen_r     <= 1'b0;
                done_r       <= 1'b0;
                wr_ptr       <= {AW{1'b0}};
                filled       <= {(AW+1){1'b0}};
                wrap_cnt     <= 32'd0;
                overflow_cnt <= 32'd0;
                drop_cnt     <= 32'd0;
                ovf_r        <= 1'b0;
                post_run     <= 1'b0;
                frz_st       <= 2'd0;
            end else if (frz_st == 2'd1) begin
                // Stage 1: clamp pre-trigger depth and compute exact trig_addr_s.
                trig_addr_s <= (late_s != 3'd0) ?
                               ((wr_ptr_s >= {{(AW-3){1'b0}}, late_s}) ?
                                (wr_ptr_s - {{(AW-3){1'b0}}, late_s}) :
                                (wr_ptr_s + DEPTH[AW-1:0] - {{(AW-3){1'b0}}, late_s})) :
                               (wr_en_s ? wr_ptr_s :
                                ((wr_ptr_s == {AW{1'b0}}) ? (DEPTH[AW-1:0] - 1'b1) :
                                 (wr_ptr_s - 1'b1)));
                if (pre_clamp_s == 16'd0)
                    pre_calc <= {(AW+1){1'b0}};
                else if ((filled_s == {(AW+1){1'b0}}) || (filled_s == 1))
                    pre_calc <= {(AW+1){1'b0}};
                else if ((filled_s - 1'b1) < pre_clamp_s)
                    pre_calc <= filled_s - 1'b1;
                else
                    pre_calc <= pre_clamp_s;
                frz_st <= 2'd2;
            end else if (frz_st == 2'd2) begin
                // Stage 2: window size only. wrap_sub starts next cycle.
                pre_use       <= pre_calc;
                window_words  <= {{(32-(AW+1)){1'b0}}, pre_calc} + 32'd1 + {16'd0, post_use};
                trig_word_off <= {{(32-(AW+1)){1'b0}}, pre_calc};
                // Buffer-relative sample offset of the trigger sample.
                trig_index_o  <= ((spw == 4'd8) ?
                                  ({{(32-(AW+1)){1'b0}}, pre_calc} << 3) :
                                  (spw == 4'd2) ?
                                  ({{(32-(AW+1)){1'b0}}, pre_calc} << 1) :
                                  ({{(32-(AW+1)){1'b0}}, pre_calc} << 2))
                                 + {29'd0, trig_lane_s};
                wrap_tmp      <= {1'b0, trig_addr_s} + DEPTH[AW:0] - pre_calc;
                frz_st        <= 2'd3;
            end else if (frz_st == 2'd3) begin
                start_addr_r <= (wrap_tmp >= DEPTH[AW:0]) ?
                                (wrap_tmp[AW-1:0] - DEPTH[AW-1:0]) :
                                wrap_tmp[AW-1:0];
                frozen_r     <= 1'b1;
                capturing    <= 1'b0;
                done_r       <= 1'b1;
                post_run     <= 1'b0;
                frz_st       <= 2'd0;
            end else if (capturing && !frozen_r) begin
                if (wr_en) begin
                    mem[wr_ptr] <= wr_data;
                    if (wr_ptr == (DEPTH - 1)) begin
                        wr_ptr   <= {AW{1'b0}};
                        wrap_cnt <= wrap_cnt + 32'd1;
                    end else
                        wr_ptr <= wr_ptr + 1'b1;
                    if (!full)
                        filled <= filled + 1'b1;
                end

                if (trig_hit && !post_run) begin
                    wr_ptr_s     <= wr_ptr;
                    late_s       <= late_eff;
                    wr_en_s      <= wr_en;
                    trig_index_s <= trig_index;
                    trig_lane_s  <= (spw == 4'd8) ? trig_index[2:0] :
                                    (spw == 4'd2) ? {2'b0, trig_index[0]} :
                                    {1'b0, trig_index[1:0]};
                    filled_s     <= filled_n;
                    pre_clamp_s  <= pre_clamp;
                    post_use     <= post_clamp;
                    if (post_clamp == 16'd0) begin
                        capturing <= 1'b0;
                        frz_st    <= 2'd1;
                    end else begin
                        post_run  <= 1'b1;
                        post_left <= post_clamp;
                    end
                end else if (post_run && wr_en) begin
                    if (post_left <= 16'd1) begin
                        capturing <= 1'b0;
                        post_run  <= 1'b0;
                        frz_st    <= 2'd1;
                    end else
                        post_left <= post_left - 16'd1;
                end
            end else if (wr_en && frozen_r) begin
                ovf_r        <= 1'b1;
                overflow_cnt <= overflow_cnt + 32'd1;
                drop_cnt     <= drop_cnt + 32'd1;
            end
        end
    end

    (* ASYNC_REG = "TRUE" *) reg [1:0] done_s;
    (* ASYNC_REG = "TRUE" *) reg [1:0] dump_s;
    always @(posedge rd_clk) begin
        if (rd_rst) begin
            done_s <= 2'b00;
            dump_s <= 2'b00;
        end else begin
            done_s <= {done_s[0], done_r};
            dump_s <= {dump_s[0], dump_req};
        end
    end

    reg [AW-1:0] rd_ptr;
    reg [31:0]   rd_left;
    reg          dumping;
    reg          dump_done;
    reg          rd_valid_r;
    assign rd_valid = rd_valid_r;

    always @(posedge rd_clk) begin
        if (rd_rst) begin
            rd_ptr     <= {AW{1'b0}};
            rd_left    <= 32'd0;
            dumping    <= 1'b0;
            dump_done  <= 1'b0;
            rd_valid_r <= 1'b0;
            rd_data    <= 32'd0;
        end else begin
            rd_valid_r <= 1'b0;
            if (!dump_s[1]) begin
                dump_done <= 1'b0;
                dumping   <= 1'b0;
                rd_left   <= 32'd0;
            end
            if (!dumping && !dump_done && dump_s[1] && done_s[1]) begin
                dumping <= 1'b1;
                rd_ptr  <= start_addr_r;
                rd_left <= window_words;
            end else if (dumping && rd_en && (rd_left != 32'd0)) begin
                rd_data    <= mem[rd_ptr];
                rd_valid_r <= 1'b1;
                rd_left    <= rd_left - 32'd1;
                if (rd_ptr == (DEPTH - 1))
                    rd_ptr <= {AW{1'b0}};
                else
                    rd_ptr <= rd_ptr + 1'b1;
                if (rd_left == 32'd1) begin
                    dumping   <= 1'b0;
                    dump_done <= 1'b1;
                end
            end
        end
    end

    (* keep = "true" *) wire [3:0] spw_keep = spw;

endmodule
