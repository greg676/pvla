`timescale 1ns / 1ps
// 8 ch / 200 MS/s cadence: enable every other 100 MHz tick (50 Mword/s).
// Host bytes must wrap 00 01 02 03 … with no skip-4 (live 38-3b hole).
module tb_la_wrap_bytes;
    reg        clk = 1'b0;
    reg        rst = 1'b1;
    reg        rate_div = 1'b0;
    wire       enable;
    wire [7:0] s0, s1, s2, s3;
    integer    i;
    integer    errors = 0;
    integer    skip4 = 0;
    integer    exp;
    integer    b0, b1, b2, b3;
    integer    prev;

    assign enable = rate_div;

    la_pattern #(.SOURCE(2'd0)) u_pat (
        .clk(clk), .rst(rst), .enable(enable),
        .s0(s0), .s1(s1), .s2(s2), .s3(s3)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst)
            rate_div <= 1'b0;
        else
            rate_div <= ~rate_div;
    end

    initial begin
        repeat (4) @(posedge clk);
        rst <= 1'b0;
        prev = -1;
        exp  = 0;
        // 128 USB words = 512 samples, two full 8-bit wraps
        for (i = 0; i < 256; i = i + 1) begin
            @(posedge clk);
            if (enable) begin
                b0 = s0; b1 = s1; b2 = s2; b3 = s3;
                if (b0 !== (exp[7:0]) || b1 !== ((exp+1) & 8'hff) ||
                    b2 !== ((exp+2) & 8'hff) || b3 !== ((exp+3) & 8'hff)) begin
                    $display("FAIL word exp=%0d got %02x %02x %02x %02x",
                             exp, b0, b1, b2, b3);
                    errors = errors + 1;
                end
                if (prev >= 0 && b0 !== ((prev + 1) & 8'hff)) begin
                    if (((b0 - prev) & 8'hff) == 5)
                        skip4 = skip4 + 1;
                    $display("FAIL step prev=%02x next=%02x", prev[7:0], b0);
                    errors = errors + 1;
                end
                prev = b3;
                exp  = (exp + 4) & 32'hff;
            end
        end
        if (skip4 != 0) begin
            $display("FAIL skip-4 count=%0d (live 38-3b pattern)", skip4);
            errors = errors + 1;
        end
        if (errors == 0)
            $display("PASS tb_la_wrap_bytes wrapping 00 01 02 03 at 50 Mword/s");
        else
            $display("FAIL tb_la_wrap_bytes errors=%0d", errors);
        $finish;
    end
endmodule
