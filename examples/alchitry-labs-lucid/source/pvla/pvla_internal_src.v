`timescale 1ns / 1ps
// Internal fabric source: counter, walking-one, or BD-routed probe_i.
// C_INPUT_PATH in the parent picks this block vs external pins -- not mixed.
//
// sample_valid is combinational with ce so the packer take and the
// counter increment happen on the same edge. A registered valid lagged
// packer ready by one cycle and punched skip-4 holes when USB stalled.
module pvla_internal_src #(
    parameter integer C_NUM_CH = 8
) (
    input  wire                clk,
    input  wire                rst,
    input  wire                ce,
    input  wire [1:0]          src,       // 0 counter  1 walking-one  2 BD probe
    input  wire [C_NUM_CH-1:0] probe_i,
    output wire [C_NUM_CH-1:0] sample_o,
    output wire                sample_valid
);

    localparam [1:0] SRC_CTR  = 2'd0;
    localparam [1:0] SRC_WALK = 2'd1;
    localparam integer WALK_W = (C_NUM_CH < 2) ? 1 : $clog2(C_NUM_CH);

    reg [31:0] n;

    assign sample_valid = ce && !rst;
    assign sample_o = (src == SRC_WALK) ? ({{(C_NUM_CH-1){1'b0}}, 1'b1} << n[WALK_W-1:0])
                    : (src == SRC_CTR)  ? n[C_NUM_CH-1:0]
                    : probe_i;

    always @(posedge clk) begin
        if (rst)
            n <= 32'd0;
        else if (ce)
            n <= n + 32'd1;
    end

endmodule
