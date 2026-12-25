`timescale 1ns / 1ps
// 4-stage sequential hardware trigger for PVLA.
//
// Per stage: channel levels (low / high / don't-care), edges
// (none / rising / falling / both), and pulse-width qualification
// (min/max duration in sample clocks). Protocol-decoder triggers
// (I2C/SPI/UART) stay on the host.
//
// Pipeline (Artix-7 100/200/400 MHz sample clocks):
//   P0  register sample + previous + index
//   P1  per-stage level/edge match
//   P2  pulse-width counters + sequential FSM
// trig_index is the P0 sample index of the matching sample.
//
// Immediate / n_stages==0 fires on the first valid sample after ARM.
// Single-stage is n_stages==1. Mismatch during a pulse count resets
// that stage; exceeding pulse_max resets the sequence to stage 0.
module pvla_seq_trigger #(
    parameter integer C_NUM_CH      = 8,
    parameter integer C_TRIG_STAGES = 4
) (
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         arm,
    input  wire                         sample_valid,
    input  wire [C_NUM_CH-1:0]          sample_i,

    input  wire [2:0]                   cfg_n_stages,
    input  wire                         cfg_immediate,
    input  wire [C_TRIG_STAGES*16-1:0]  cfg_level_val,
    input  wire [C_TRIG_STAGES*16-1:0]  cfg_level_care,
    input  wire [C_TRIG_STAGES*32-1:0]  cfg_edge_kind,
    input  wire [C_TRIG_STAGES*16-1:0]  cfg_pulse_min,
    input  wire [C_TRIG_STAGES*16-1:0]  cfg_pulse_max,

    output reg                          trig_hit,
    output reg  [31:0]                  trig_index,
    output reg  [2:0]                   stage_o,
    output reg                          seq_reset,
    output reg                          stage_reset
);

    localparam integer STAGES = (C_TRIG_STAGES < 1) ? 1 :
                                (C_TRIG_STAGES > 4) ? 4 : C_TRIG_STAGES;
    localparam integer CH     = (C_NUM_CH > 16) ? 16 : C_NUM_CH;

    // ── P0: sample, previous, index ──────────────────────────────
    reg [CH-1:0] samp_p0;
    reg [CH-1:0] prev_p0;
    reg          valid_p0;
    reg          armed_p0;
    reg [31:0]   idx_p0;
    reg          have_prev;

    wire [CH-1:0] samp_ch = sample_i[CH-1:0];

    always @(posedge clk) begin
        if (rst || !arm) begin
            samp_p0   <= {CH{1'b0}};
            prev_p0   <= {CH{1'b0}};
            valid_p0  <= 1'b0;
            armed_p0  <= 1'b0;
            idx_p0    <= 32'd0;
            have_prev <= 1'b0;
        end else begin
            valid_p0 <= sample_valid;
            armed_p0 <= 1'b1;
            if (sample_valid) begin
                prev_p0   <= have_prev ? samp_p0 : samp_ch;
                samp_p0   <= samp_ch;
                have_prev <= 1'b1;
                idx_p0    <= have_prev ? (idx_p0 + 32'd1) : 32'd0;
            end
        end
    end

    // ── P1: per-stage match ──────────────────────────────────────
    wire [STAGES-1:0] match_c;
    genvar gs, gc;
    generate
        for (gs = 0; gs < STAGES; gs = gs + 1) begin : g_stage
            wire [15:0] lval  = cfg_level_val[gs*16 +: 16];
            wire [15:0] lcare = cfg_level_care[gs*16 +: 16];
            wire [31:0] ekind = cfg_edge_kind[gs*32 +: 32];
            wire [CH-1:0] lvl_ok;
            wire [CH-1:0] edg_ok;
            wire [CH-1:0] edg_en;
            for (gc = 0; gc < CH; gc = gc + 1) begin : g_ch
                wire        care = lcare[gc];
                wire        want = lval[gc];
                wire [1:0]  ek   = ekind[gc*2 +: 2];
                wire        rise = ~prev_p0[gc] & samp_p0[gc];
                wire        fall =  prev_p0[gc] & ~samp_p0[gc];
                assign lvl_ok[gc] = !care || (samp_p0[gc] == want);
                assign edg_en[gc] = (ek != 2'b00);
                assign edg_ok[gc] = (ek == 2'b00) ? 1'b1 :
                                    (ek == 2'b01) ? rise :
                                    (ek == 2'b10) ? fall :
                                                    (rise | fall);
            end
            // Edges need a previous sample. Level-only may fire on sample 0.
            wire any_edge = |edg_en;
            assign match_c[gs] = (&lvl_ok) && (&edg_ok) && (!any_edge || have_prev);
        end
    endgenerate

    reg [STAGES-1:0] match_p1;
    reg [STAGES-1:0] match_p2;
    reg              valid_p1;
    reg [31:0]       idx_p1;
    always @(posedge clk) begin
        if (rst || !arm) begin
            match_p1 <= {STAGES{1'b0}};
            match_p2 <= {STAGES{1'b0}};
            valid_p1 <= 1'b0;
            idx_p1   <= 32'd0;
        end else begin
            match_p1 <= match_c;
            match_p2 <= match_p1;
            valid_p1 <= valid_p0 && armed_p0;
            idx_p1   <= idx_p0;
        end
    end

    // ── P2: register pulse limits / match so 200 MHz compares are local ─
    wire [2:0] n_st = (cfg_n_stages == 3'd0) ? 3'd1 :
                      (cfg_n_stages > STAGES[2:0]) ? STAGES[2:0] :
                      cfg_n_stages;

    reg [2:0]  stage_r;
    reg [15:0] pw_r;
    reg        fired_r;
    reg        in_pulse;
    reg        fire_r;
    reg [31:0] idx_fire_r;
    reg [15:0] pmin_r, pmax_r, pw_next_r;
    reg        instant_r, last_r, match_r, valid_p2;
    reg [31:0] idx_p2;
    reg        ge_min_r, gt_max_r, in_range_r;
    reg        pw_ge_min_r, pw_le_max_r, pw_gt_max_r;

    wire [15:0] pmin_c = cfg_pulse_min[stage_r*16 +: 16];
    wire [15:0] pmax_c = cfg_pulse_max[stage_r*16 +: 16];
    wire [15:0] pw_next_c = (pw_r != 16'hFFFF) ? (pw_r + 16'd1) : pw_r;

    always @(posedge clk) begin
        if (rst || !arm) begin
            pmin_r    <= 16'd0;
            pmax_r    <= 16'd0;
            pw_next_r <= 16'd0;
            instant_r <= 1'b1;
            last_r    <= 1'b0;
            match_r   <= 1'b0;
            valid_p2  <= 1'b0;
            idx_p2    <= 32'd0;
            ge_min_r  <= 1'b0;
            gt_max_r  <= 1'b0;
            in_range_r<= 1'b0;
            pw_ge_min_r <= 1'b0;
            pw_le_max_r <= 1'b0;
            pw_gt_max_r <= 1'b0;
        end else begin
            pmin_r    <= pmin_c;
            pmax_r    <= pmax_c;
            pw_next_r <= pw_next_c;
            instant_r <= (pmin_c == 16'd0) && (pmax_c == 16'd0);
            last_r    <= (stage_r + 3'd1) >= n_st;
            match_r   <= match_p1[stage_r[1:0]];
            valid_p2  <= valid_p1;
            idx_p2    <= idx_p1;
        end
    end

    // ── P3: pulse decisions use compares registered on the previous
    // cycle. The 16-bit CARRY4 magnitude check ends at those flops and
    // does not reach stage_r / pw_r in the same 5 ns cycle.
    reg [15:0] pw_n;
    reg [2:0]  st_n;
    reg [15:0] pmin_n, pmax_n;
    reg [15:0] pw_n_next;
    always @(posedge clk) begin
        if (rst || !arm) begin
            trig_hit    <= 1'b0;
            trig_index  <= 32'd0;
            stage_o     <= 3'd0;
            seq_reset   <= 1'b0;
            stage_reset <= 1'b0;
            stage_r     <= 3'd0;
            pw_r        <= 16'd0;
            fired_r     <= 1'b0;
            in_pulse    <= 1'b0;
            fire_r      <= 1'b0;
            idx_fire_r  <= 32'd0;
            ge_min_r    <= 1'b0;
            gt_max_r    <= 1'b0;
            pw_ge_min_r <= 1'b0;
            pw_le_max_r <= 1'b1;
            pw_gt_max_r <= 1'b0;
        end else begin
            // Output strobe is a flop. trig_index CE must not see the
            // pulse-width CARRY4 compare (200 MHz pw_r -> trig_index/CE).
            fire_r   <= 1'b0;
            trig_hit <= fire_r;
            if (fire_r)
                trig_index <= idx_fire_r;
            seq_reset   <= 1'b0;
            stage_reset <= 1'b0;
            stage_o     <= stage_r;

            pw_n = pw_r;
            st_n = stage_r;

            if (!fired_r && valid_p1 &&
                (cfg_immediate || (cfg_n_stages == 3'd0))) begin
                fire_r     <= 1'b1;
                idx_fire_r <= idx_p1;
                fired_r    <= 1'b1;
            end else if (!fired_r && valid_p1 &&
                         (pmin_c == 16'd0) && (pmax_c == 16'd0)) begin
                if (match_p1[stage_r[1:0]]) begin
                    if ((stage_r + 3'd1) >= n_st) begin
                        fire_r     <= 1'b1;
                        idx_fire_r <= idx_p1;
                        fired_r    <= 1'b1;
                    end else begin
                        st_n = stage_r + 3'd1;
                        pw_n = 16'd0;
                        in_pulse <= 1'b0;
                    end
                end
            end else if (!fired_r && valid_p2 &&
                         !((pmin_c == 16'd0) && (pmax_c == 16'd0))) begin
                if (match_p2[stage_r[1:0]]) begin
                    in_pulse <= 1'b1;
                    pw_n = (pw_r != 16'hFFFF) ? (pw_r + 16'd1) : pw_r;
                    if ((pmax_c == 16'd0) && (pmin_c != 16'd0) && ge_min_r) begin
                        if ((stage_r + 3'd1) >= n_st) begin
                            fire_r     <= 1'b1;
                            idx_fire_r <= idx_p2;
                            fired_r    <= 1'b1;
                        end else begin
                            st_n = stage_r + 3'd1;
                            pw_n = 16'd0;
                            in_pulse <= 1'b0;
                        end
                    end else if (gt_max_r) begin
                        st_n = 3'd0;
                        pw_n = 16'd0;
                        in_pulse <= 1'b0;
                        seq_reset <= 1'b1;
                    end
                end else if (in_pulse) begin
                    if (pw_ge_min_r && pw_le_max_r) begin
                        if ((stage_r + 3'd1) >= n_st) begin
                            fire_r     <= 1'b1;
                            idx_fire_r <= idx_p2;
                            fired_r    <= 1'b1;
                        end else begin
                            st_n = stage_r + 3'd1;
                            pw_n = 16'd0;
                            in_pulse <= 1'b0;
                        end
                    end else begin
                        pw_n = 16'd0;
                        in_pulse <= 1'b0;
                        stage_reset <= 1'b1;
                    end
                end
            end

            stage_r <= st_n;
            pw_r    <= pw_n;
            // Refresh compares from the count and stage this cycle
            // produces, so the next sample sees flags for the new pw_r.
            pmin_n = cfg_pulse_min[st_n*16 +: 16];
            pmax_n = cfg_pulse_max[st_n*16 +: 16];
            pw_n_next = (pw_n != 16'hFFFF) ? (pw_n + 16'd1) : pw_n;
            ge_min_r    <= (pw_n_next >= pmin_n);
            gt_max_r    <= (pmax_n != 16'd0) && (pw_n_next > pmax_n);
            pw_ge_min_r <= (pw_n >= pmin_n);
            pw_le_max_r <= (pmax_n == 16'd0) || (pw_n <= pmax_n);
            pw_gt_max_r <= (pmax_n != 16'd0) && (pw_n > pmax_n);
        end
    end

endmodule
