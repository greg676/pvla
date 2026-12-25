`timescale 1ns / 1ps
// Circular pre-trigger BRAM. Pure block RAM, no DDR3/MIG.
//
// C_PRETRIG_BRAM RAMB36 (4–40, default 16) × 1024 × 32-bit packed words
// = 64 KiB at the default, well above 16k samples at 4/8/16 packing.
//
// Write while capturing. After trigger, keep C_POST words, then freeze.
// Dump walks the captured window from (trig_addr - pre_words) with wrap.
// No freeze-dump bank flags: dump starts only after the window is frozen.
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

    wire [15:0] pre_clamp  = pre_words;
    wire [15:0] post_clamp = post_words;
    wire        full       = (filled == DEPTH[AW:0]);
    wire [AW:0] filled_n   = (wr_en && !full) ? (filled + 1'b1) : filled;

    assign frozen          = frozen_r;
    assign capture_done    = done_r;
    assign overflow_sticky = ovf_r;

    wire [3:0] spw = (samp_per_word == 4'd0) ? 4'd4 : samp_per_word;

    function [AW-1:0] wrap_sub;
        input [AW-1:0] base;
        input [15:0]   sub;
        reg   [AW:0]   tmp;
        begin
            tmp = {1'b0, base} + DEPTH[AW:0] - sub;
            wrap_sub = (tmp >= DEPTH) ? (tmp - DEPTH) : tmp[AW-1:0];
        end
    endfunction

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
        end else if (arm && !capturing && !frozen_r) begin
            capturing    <= 1'b1;
            done_r       <= 1'b0;
            wr_ptr       <= {AW{1'b0}};
            filled       <= {(AW+1){1'b0}};
            wrap_cnt     <= 32'd0;
            overflow_cnt <= 32'd0;
            drop_cnt     <= 32'd0;
            ovf_r        <= 1'b0;
            post_run     <= 1'b0;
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
                trig_addr    <= wr_en ? wr_ptr :
                                (wr_ptr == {AW{1'b0}}) ? (DEPTH - 1) :
                                (wr_ptr - 1'b1);
                trig_index_o <= trig_index;
                if ((filled_n == {(AW+1){1'b0}}) || (filled_n == 1))
                    pre_use <= 16'd0;
                else if ((filled_n - 1) < pre_clamp)
                    pre_use <= filled_n[AW:0] - 16'd1;
                else
                    pre_use <= pre_clamp;
                post_use <= post_clamp;
                if (post_clamp == 16'd0) begin
                    frozen_r      <= 1'b1;
                    capturing     <= 1'b0;
                    done_r        <= 1'b1;
                    window_words  <= {16'd0, ((filled_n == 0) ? 16'd0 :
                                      ((filled_n - 1) < pre_clamp) ?
                                      (filled_n[AW:0] - 16'd1) : pre_clamp)} + 32'd1;
                    trig_word_off <= {16'd0, ((filled_n <= 1) ? 16'd0 :
                                      ((filled_n - 1) < pre_clamp) ?
                                      (filled_n[AW:0] - 16'd1) : pre_clamp)};
                    start_addr_r  <= wrap_sub(
                        wr_en ? wr_ptr :
                        (wr_ptr == {AW{1'b0}}) ? (DEPTH - 1) :
                        (wr_ptr - 1'b1),
                        ((filled_n <= 1) ? 16'd0 :
                         ((filled_n - 1) < pre_clamp) ?
                         (filled_n[AW:0] - 16'd1) : pre_clamp));
                end else begin
                    post_run  <= 1'b1;
                    post_left <= post_clamp;
                end
            end else if (post_run && wr_en) begin
                if (post_left <= 16'd1) begin
                    frozen_r      <= 1'b1;
                    capturing     <= 1'b0;
                    done_r        <= 1'b1;
                    post_run      <= 1'b0;
                    window_words  <= {16'd0, pre_use} + 32'd1 + {16'd0, post_use};
                    trig_word_off <= {16'd0, pre_use};
                    start_addr_r  <= wrap_sub(trig_addr, pre_use);
                end else
                    post_left <= post_left - 16'd1;
            end
        end else if (wr_en && frozen_r) begin
            ovf_r        <= 1'b1;
            overflow_cnt <= overflow_cnt + 32'd1;
            drop_cnt     <= drop_cnt + 32'd1;
        end
    end

    // Snapshot is stable after freeze; 2FF done then copy into rd_clk.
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
            if (!dump_s[1])
                dump_done <= 1'b0;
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
