// Behavioral stand-ins so Icarus can elaborate the catalog IP.
// These are not timing models. Vivado uses the real UNISIM cells.
`timescale 1ns / 1ps

module BUFG (
    input  wire I,
    output wire O
);
    assign O = I;
endmodule

module BUFGMUX_CTRL (
    input  wire I0,
    input  wire I1,
    input  wire S,
    output wire O
);
    assign O = S ? I1 : I0;
endmodule

module MMCME2_ADV #(
    parameter BANDWIDTH = "OPTIMIZED",
    parameter real CLKFBOUT_MULT_F = 5.0,
    parameter real CLKIN1_PERIOD = 10.0,
    parameter real CLKOUT0_DIVIDE_F = 1.0,
    parameter integer CLKOUT1_DIVIDE = 1,
    parameter integer CLKOUT2_DIVIDE = 1,
    parameter integer CLKOUT3_DIVIDE = 1,
    parameter integer CLKOUT4_DIVIDE = 1,
    parameter integer CLKOUT5_DIVIDE = 1,
    parameter integer CLKOUT6_DIVIDE = 1,
    parameter DIVCLK_DIVIDE = 1,
    parameter CLKOUT4_CASCADE = "FALSE",
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter real CLKIN2_PERIOD = 10.0,
    parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter real CLKOUT0_PHASE = 0.0,
    parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter real CLKOUT1_PHASE = 0.0,
    parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter real CLKOUT2_PHASE = 0.0,
    parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter real CLKOUT3_PHASE = 0.0,
    parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter real CLKOUT4_PHASE = 0.0,
    parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter real CLKOUT5_PHASE = 0.0,
    parameter real CLKOUT6_DUTY_CYCLE = 0.5,
    parameter real CLKOUT6_PHASE = 0.0,
    parameter COMPENSATION = "ZHOLD",
    parameter real REF_JITTER1 = 0.01,
    parameter real REF_JITTER2 = 0.01,
    parameter STARTUP_WAIT = "FALSE"
) (
    output wire CLKFBOUT,
    output wire CLKFBOUTB,
    output wire CLKOUT0,
    output wire CLKOUT0B,
    output wire CLKOUT1,
    output wire CLKOUT1B,
    output wire CLKOUT2,
    output wire CLKOUT2B,
    output wire CLKOUT3,
    output wire CLKOUT3B,
    output wire CLKOUT4,
    output wire CLKOUT5,
    output wire CLKOUT6,
    output wire [15:0] DO,
    output wire DRDY,
    output wire PSDONE,
    output reg  LOCKED,
    input  wire CLKFBIN,
    input  wire CLKIN1,
    input  wire CLKIN2,
    input  wire CLKINSEL,
    input  wire [6:0] DADDR,
    input  wire DCLK,
    input  wire DEN,
    input  wire [15:0] DI,
    input  wire DWE,
    input  wire PSCLK,
    input  wire PSEN,
    input  wire PSINCDEC,
    input  wire PWRDWN,
    input  wire RST
);
    assign CLKFBOUT  = CLKIN1;
    assign CLKFBOUTB = ~CLKIN1;
    assign CLKOUT0   = CLKIN1;
    assign CLKOUT0B  = ~CLKIN1;
    assign CLKOUT1   = CLKIN1;
    assign CLKOUT1B  = ~CLKIN1;
    assign CLKOUT2   = CLKIN1;
    assign CLKOUT2B  = ~CLKIN1;
    assign CLKOUT3   = CLKIN1;
    assign CLKOUT3B  = ~CLKIN1;
    assign CLKOUT4   = CLKIN1;
    assign CLKOUT5   = CLKIN1;
    assign CLKOUT6   = CLKIN1;
    assign DO        = 16'h0;
    assign DRDY      = 1'b0;
    assign PSDONE    = 1'b0;
    always @(posedge CLKIN1 or posedge RST) begin
        if (RST)
            LOCKED <= 1'b0;
        else
            LOCKED <= 1'b1;
    end
endmodule
