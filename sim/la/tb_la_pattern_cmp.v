`timescale 1ns / 1ps
// Packed-byte compare: oldest sample is byte 0. First match wins the offset.
module tb_la_pattern_cmp;
    reg  [31:0] word;
    reg  [7:0]  pattern;
    wire        hit;
    wire [1:0]  byte_off;
    integer     errors = 0;

    la_pattern_cmp u_cmp (
        .word     (word),
        .pattern  (pattern),
        .hit      (hit),
        .byte_off (byte_off)
    );

    initial begin
        word = 32'h03020100;
        pattern = 8'h00;
        #1;
        if (!hit || byte_off !== 2'd0) begin
            $display("FAIL 00 at byte0 hit=%0d off=%0d", hit, byte_off);
            errors = errors + 1;
        end
        pattern = 8'h02;
        #1;
        if (!hit || byte_off !== 2'd2) begin
            $display("FAIL 02 at byte2 hit=%0d off=%0d", hit, byte_off);
            errors = errors + 1;
        end
        pattern = 8'h54;
        #1;
        if (hit) begin
            $display("FAIL 54 should miss on 00 01 02 03");
            errors = errors + 1;
        end
        word = 32'h57565554;
        #1;
        if (!hit || byte_off !== 2'd0) begin
            $display("FAIL 54 at 54 55 56 57 hit=%0d off=%0d", hit, byte_off);
            errors = errors + 1;
        end
        word = {8'h54, 8'h54, 8'h00, 8'h01};
        #1;
        if (!hit || byte_off !== 2'd2) begin
            $display("FAIL first-match offset got %0d", byte_off);
            errors = errors + 1;
        end
        if (errors == 0)
            $display("PASS tb_la_pattern_cmp");
        else
            $display("FAIL tb_la_pattern_cmp errors=%0d", errors);
        $finish;
    end
endmodule
