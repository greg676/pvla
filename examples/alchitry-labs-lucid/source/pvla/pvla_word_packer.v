`timescale 1ns / 1ps
// Visible 32-bit USB packer: N samples fill one little-endian word.
//
//   4 ch  -> 8 nibble groups in one 32-bit reg. Same 4-bit sample
//            into each nibble (mux/CE tree). [3:0]=t+0 ... [31:28]=t+7
//   8 ch  -> 4 byte groups.     [7:0]=t+0  ... [31:24]=t+3
//  16 ch  -> 2 halfword groups. [15:0]=t+0 ... [31:16]=t+1
//
// BE at the PHY is 4'hF. Every DATA bit is a packed sample bit
// (4 ch uses [31:28] as sample t+7, not "unused").
// One width per instance. Capture keeps u_pack4, u_pack8, u_pack16 live.
//
// Reset is a local registered copy, and !arm is a clock-enable clear
// rather than a combo reset. Combo rst||!arm made a 400 MHz path from
// the sample / BRAM WRCLK domain into the pack4 word register reset
// (Vivado: 2.5 ns period vs ~3.37 ns). Packing stays one sample per
// clock so 4/8/16 golden words do not slip.
module pvla_word_packer #(
    parameter integer C_NUM_CH = 8
) (
    input  wire                clk,
    input  wire                rst,
    input  wire                arm,
    input  wire [C_NUM_CH-1:0] sample_i,
    input  wire                sample_valid,
    output wire                sample_ready,
    (* keep = "true" *) output reg [31:0] word_o,
    output reg                 word_valid,
    input  wire                word_ready
);

    (* keep = "true" *) reg rst_r = 1'b1;
    (* keep = "true" *) reg arm_r = 1'b0;
    always @(posedge clk) begin
        rst_r <= rst;
        arm_r <= arm;
    end

    wire stall = word_valid && !word_ready;
    assign sample_ready = arm_r && !stall && !rst_r;

    generate
        if (C_NUM_CH == 4) begin : g_pack4
            // 32-bit reg, 8 nibble groups. Same 4-bit sample into each nibble.
            (* keep = "true" *) reg [31:0] word;
            reg [2:0] nibble_sel;
            wire take = sample_valid && sample_ready;
            wire [7:0] nibble_we = take ? (8'b1 << nibble_sel) : 8'b0;
            always @(posedge clk) begin
                if (rst_r) begin
                    word       <= 32'h0;
                    nibble_sel <= 3'd0;
                    word_o     <= 32'h0;
                    word_valid <= 1'b0;
                end else if (!arm_r) begin
                    word       <= 32'h0;
                    nibble_sel <= 3'd0;
                    word_valid <= 1'b0;
                end else begin
                    if (word_valid && word_ready)
                        word_valid <= 1'b0;
                    if (take) begin
                        if (nibble_we[0]) word[3:0]   <= sample_i;
                        if (nibble_we[1]) word[7:4]   <= sample_i;
                        if (nibble_we[2]) word[11:8]  <= sample_i;
                        if (nibble_we[3]) word[15:12] <= sample_i;
                        if (nibble_we[4]) word[19:16] <= sample_i;
                        if (nibble_we[5]) word[23:20] <= sample_i;
                        if (nibble_we[6]) word[27:24] <= sample_i;
                        if (nibble_we[7]) word[31:28] <= sample_i;
                        if (nibble_sel == 3'd7) begin
                            word_o[27:0]  <= word[27:0];
                            word_o[31:28] <= sample_i;
                            word_valid    <= 1'b1;
                            word       <= 32'h0;
                            nibble_sel <= 3'd0;
                        end else
                            nibble_sel <= nibble_sel + 3'd1;
                    end
                end
            end
        end else if (C_NUM_CH == 16) begin : g_pack16
            (* keep = "true" *) reg [31:0] word;
            reg half_sel;
            wire take = sample_valid && sample_ready;
            always @(posedge clk) begin
                if (rst_r) begin
                    word       <= 32'h0;
                    half_sel   <= 1'b0;
                    word_o     <= 32'h0;
                    word_valid <= 1'b0;
                end else if (!arm_r) begin
                    word       <= 32'h0;
                    half_sel   <= 1'b0;
                    word_valid <= 1'b0;
                end else begin
                    if (word_valid && word_ready)
                        word_valid <= 1'b0;
                    if (take) begin
                        if (!half_sel) begin
                            word[15:0] <= sample_i;
                            half_sel   <= 1'b1;
                        end else begin
                            word[31:16]   <= sample_i;
                            word_o[15:0]  <= word[15:0];
                            word_o[31:16] <= sample_i;
                            word_valid    <= 1'b1;
                            word        <= 32'h0;
                            half_sel    <= 1'b0;
                        end
                    end
                end
            end
        end else begin : g_pack8
            // 32-bit reg, 4 byte groups. Same 8-bit sample into each byte.
            (* keep = "true" *) reg [31:0] word;
            reg [1:0] byte_sel;
            wire take = sample_valid && sample_ready;
            wire [3:0] byte_we = take ? (4'b1 << byte_sel) : 4'b0;
            always @(posedge clk) begin
                if (rst_r) begin
                    word       <= 32'h0;
                    byte_sel   <= 2'd0;
                    word_o     <= 32'h0;
                    word_valid <= 1'b0;
                end else if (!arm_r) begin
                    word       <= 32'h0;
                    byte_sel   <= 2'd0;
                    word_valid <= 1'b0;
                end else begin
                    if (word_valid && word_ready)
                        word_valid <= 1'b0;
                    if (take) begin
                        if (byte_we[0]) word[7:0]   <= sample_i;
                        if (byte_we[1]) word[15:8]  <= sample_i;
                        if (byte_we[2]) word[23:16] <= sample_i;
                        if (byte_we[3]) word[31:24] <= sample_i;
                        if (byte_sel == 2'd3) begin
                            word_o[23:0]  <= word[23:0];
                            word_o[31:24] <= sample_i;
                            word_valid    <= 1'b1;
                            word       <= 32'h0;
                            byte_sel   <= 2'd0;
                        end else
                            byte_sel <= byte_sel + 2'd1;
                    end
                end
            end
        end
    endgenerate

endmodule
