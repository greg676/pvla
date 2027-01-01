`timescale 1ns / 1ps
// 8-bit packed-byte compare on one FT601 word (8 ch = 4 samples/word).
// Oldest sample is DATA[7:0] (USB byte 0). One-shot lock is the caller's
// job: this module is combinational. No I2C/SPI/UART state -- PD-output
// match stays on the host.
module la_pattern_cmp (
    input  wire [31:0] word,
    input  wire [7:0]  pattern,
    output wire        hit,
    output wire [1:0]  byte_off
);

    wire m0 = (word[7:0]   == pattern);
    wire m1 = (word[15:8]  == pattern);
    wire m2 = (word[23:16] == pattern);
    wire m3 = (word[31:24] == pattern);

    assign hit      = m0 | m1 | m2 | m3;
    assign byte_off = m0 ? 2'd0 :
                      m1 ? 2'd1 :
                      m2 ? 2'd2 : 2'd3;

endmodule
