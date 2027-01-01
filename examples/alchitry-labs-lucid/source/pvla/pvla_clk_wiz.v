`timescale 1ns / 1ps
// Clocking Wizard shape (PG065): up to 7 outputs with per-output enables.
// Not a nested clk_wiz .xci (zip catalog cannot vendor a 2025.2 xci here).
// Primitive is MMCME2_ADV -- the same cell Clocking Wizard emits.
//
//   clk_in1  = ft_clk 100 MHz
//   clk_out1 = 100 MHz  ENABLE  -> 16 ch (halfword clock)
//   clk_out2 = 200 MHz  ENABLE  ->  8 ch (byte clock)
//   clk_out3 = 400 MHz  ENABLE  ->  4 ch (nibble clock)
//   clk_out4..7 ENABLE off (ports exist, held 0)
//
// VCO = 800 MHz. Artix-7 -1 safe. Advertised 400/200/100 = 50 Mword/s USB.
module pvla_clk_wiz #(
    parameter integer CLKOUT1_USED = 1,
    parameter integer CLKOUT2_USED = 1,
    parameter integer CLKOUT3_USED = 1,
    parameter integer CLKOUT4_USED = 0,
    parameter integer CLKOUT5_USED = 0,
    parameter integer CLKOUT6_USED = 0,
    parameter integer CLKOUT7_USED = 0
) (
    input  wire clk_in1,
    input  wire reset,
    (* keep = "true" *) output wire clk_out1,
    (* keep = "true" *) output wire clk_out2,
    (* keep = "true" *) output wire clk_out3,
    (* keep = "true" *) output wire clk_out4,
    (* keep = "true" *) output wire clk_out5,
    (* keep = "true" *) output wire clk_out6,
    (* keep = "true" *) output wire clk_out7,
    output wire locked
);

    wire clkfb_unbuf, clkfb;
    wire c0, c1, c2, c3, c4, c5, c6;
    wire b0, b1, b2, b3, b4, b5, b6;

    MMCME2_ADV #(
        .BANDWIDTH            ("OPTIMIZED"),
        .CLKFBOUT_MULT_F      (8.000),
        .CLKFBOUT_PHASE       (0.000),
        .CLKIN1_PERIOD        (10.000),
        .CLKIN2_PERIOD        (10.000),
        .CLKOUT0_DIVIDE_F     (8.000),
        .CLKOUT0_DUTY_CYCLE   (0.500),
        .CLKOUT0_PHASE        (0.000),
        .CLKOUT1_DIVIDE       (4),
        .CLKOUT1_DUTY_CYCLE   (0.500),
        .CLKOUT1_PHASE        (0.000),
        .CLKOUT2_DIVIDE       (2),
        .CLKOUT2_DUTY_CYCLE   (0.500),
        .CLKOUT2_PHASE        (0.000),
        .CLKOUT3_DIVIDE       (16),
        .CLKOUT3_DUTY_CYCLE   (0.500),
        .CLKOUT3_PHASE        (0.000),
        .CLKOUT4_DIVIDE       (32),
        .CLKOUT4_DUTY_CYCLE   (0.500),
        .CLKOUT4_PHASE        (0.000),
        .CLKOUT5_DIVIDE       (64),
        .CLKOUT5_DUTY_CYCLE   (0.500),
        .CLKOUT5_PHASE        (0.000),
        .CLKOUT6_DIVIDE       (80),
        .CLKOUT6_DUTY_CYCLE   (0.500),
        .CLKOUT6_PHASE        (0.000),
        .COMPENSATION         ("ZHOLD"),
        .DIVCLK_DIVIDE        (1),
        .REF_JITTER1          (0.010),
        .REF_JITTER2          (0.010),
        .STARTUP_WAIT         ("FALSE"),
        .CLKOUT4_CASCADE      ("FALSE")
    ) u_mmcm (
        .CLKFBOUT     (clkfb_unbuf),
        .CLKFBOUTB    (),
        .CLKOUT0      (c0),
        .CLKOUT0B     (),
        .CLKOUT1      (c1),
        .CLKOUT1B     (),
        .CLKOUT2      (c2),
        .CLKOUT2B     (),
        .CLKOUT3      (c3),
        .CLKOUT3B     (),
        .CLKOUT4      (c4),
        .CLKOUT5      (c5),
        .CLKOUT6      (c6),
        .DO           (),
        .DRDY         (),
        .PSDONE       (),
        .LOCKED       (locked),
        .CLKFBIN      (clkfb),
        .CLKIN1       (clk_in1),
        .CLKIN2       (1'b0),
        .CLKINSEL     (1'b1),
        .DADDR        (7'h0),
        .DCLK         (1'b0),
        .DEN          (1'b0),
        .DI           (16'h0),
        .DWE          (1'b0),
        .PSCLK        (1'b0),
        .PSEN         (1'b0),
        .PSINCDEC     (1'b0),
        .PWRDWN       (1'b0),
        .RST          (reset)
    );

    BUFG u_fb (.I(clkfb_unbuf), .O(clkfb));

    generate
        if (CLKOUT1_USED != 0) begin : g_out1
            BUFG u_b (.I(c0), .O(b0));
        end else begin : g_no1
            assign b0 = 1'b0;
        end
        if (CLKOUT2_USED != 0) begin : g_out2
            BUFG u_b (.I(c1), .O(b1));
        end else begin : g_no2
            assign b1 = 1'b0;
        end
        if (CLKOUT3_USED != 0) begin : g_out3
            BUFG u_b (.I(c2), .O(b2));
        end else begin : g_no3
            assign b2 = 1'b0;
        end
        if (CLKOUT4_USED != 0) begin : g_out4
            BUFG u_b (.I(c3), .O(b3));
        end else begin : g_no4
            assign b3 = 1'b0;
        end
        if (CLKOUT5_USED != 0) begin : g_out5
            BUFG u_b (.I(c4), .O(b4));
        end else begin : g_no5
            assign b4 = 1'b0;
        end
        if (CLKOUT6_USED != 0) begin : g_out6
            BUFG u_b (.I(c5), .O(b5));
        end else begin : g_no6
            assign b5 = 1'b0;
        end
        if (CLKOUT7_USED != 0) begin : g_out7
            BUFG u_b (.I(c6), .O(b6));
        end else begin : g_no7
            assign b6 = 1'b0;
        end
    endgenerate

    assign clk_out1 = b0;
    assign clk_out2 = b1;
    assign clk_out3 = b2;
    assign clk_out4 = b3;
    assign clk_out5 = b4;
    assign clk_out6 = b5;
    assign clk_out7 = b6;

endmodule
