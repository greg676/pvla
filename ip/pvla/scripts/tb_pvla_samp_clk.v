`timescale 1ns / 1ps
// Clock-select check: wizard C_NUM_CH picks 400/200/100 MHz with no BUFGMUX.
// Periods are shortened (4/8/16 ns) so Icarus can count edges quickly.
module tb_pvla_samp_clk;
    reg clk100 = 1'b0;
    reg clk200 = 1'b0;
    reg clk400 = 1'b0;
    wire samp4, samp8, samp16;
    integer n4 = 0, n8 = 0, n16 = 0;
    integer fail = 0;

    always #8 clk100 = ~clk100; // 16 ns period stand-in for 100 MHz
    always #4 clk200 = ~clk200; //  8 ns period stand-in for 200 MHz
    always #2 clk400 = ~clk400; //  4 ns period stand-in for 400 MHz

    pvla_samp_clk #(.C_NUM_CH(4))  u4  (.clk100(clk100), .clk200(clk200), .clk400(clk400), .samp_clk(samp4));
    pvla_samp_clk #(.C_NUM_CH(8))  u8  (.clk100(clk100), .clk200(clk200), .clk400(clk400), .samp_clk(samp8));
    pvla_samp_clk #(.C_NUM_CH(16)) u16 (.clk100(clk100), .clk200(clk200), .clk400(clk400), .samp_clk(samp16));

    always @(posedge samp4)  n4  = n4  + 1;
    always @(posedge samp8)  n8  = n8  + 1;
    always @(posedge samp16) n16 = n16 + 1;

    initial begin
        #160;
        // 160 ns: 400 MHz-stand-in ~40 edges, 200 ~20, 100 ~10.
        if (n4 < 35 || n4 > 45) begin
            $display("FAIL 4ch samp_clk edges=%0d (expect ~40)", n4);
            fail = fail + 1;
        end
        if (n8 < 17 || n8 > 23) begin
            $display("FAIL 8ch samp_clk edges=%0d (expect ~20)", n8);
            fail = fail + 1;
        end
        if (n16 < 8 || n16 > 12) begin
            $display("FAIL 16ch samp_clk edges=%0d (expect ~10)", n16);
            fail = fail + 1;
        end
        if (samp4 !== clk400) begin
            $display("FAIL 4ch samp_clk is not clk400");
            fail = fail + 1;
        end
        if (samp8 !== clk200) begin
            $display("FAIL 8ch samp_clk is not clk200");
            fail = fail + 1;
        end
        if (samp16 !== clk100) begin
            $display("FAIL 16ch samp_clk is not clk100");
            fail = fail + 1;
        end
        if (fail == 0) begin
            $display("PASS tb_pvla_samp_clk 4/8/16 -> 400/200/100");
            $finish;
        end else begin
            $display("FAIL tb_pvla_samp_clk (%0d)", fail);
            $fatal(1);
        end
    end
endmodule
