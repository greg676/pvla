`timescale 1ns / 1ps
// 8ch packer + wrapping counter on the same clock. Host bytes must be
// 00 01 02 03 … with no skip-4. word_ready held (USB keeping up).
module tb_pvla_pack8_counter;
    reg         clk = 1'b0;
    reg         rst = 1'b1;
    wire [7:0]  sample;
    wire        sample_valid;
    wire        sample_ready;
    wire [31:0] word;
    wire        word_valid;
    integer     i;
    integer     errors = 0;
    integer     skip4 = 0;
    integer     got_bytes = 0;
    integer     exp;
    integer     prev;
    integer     b;

    always #2.5 clk = ~clk; // 200 MHz sample clock

    pvla_internal_src #(.C_NUM_CH(8)) u_src (
        .clk          (clk),
        .rst          (rst),
        .ce           (!rst && sample_ready),
        .src          (2'd0),
        .probe_i      (8'd0),
        .sample_o     (sample),
        .sample_valid (sample_valid)
    );

    pvla_word_packer #(.C_NUM_CH(8)) u_pack (
        .clk          (clk),
        .rst          (rst),
        .arm          (!rst),
        .sample_i     (sample),
        .sample_valid (sample_valid),
        .sample_ready (sample_ready),
        .word_o       (word),
        .word_valid   (word_valid),
        .word_ready   (1'b1)
    );

    initial begin
        exp  = 0;
        prev = -1;
        repeat (8) @(posedge clk);
        rst <= 1'b0;
        for (i = 0; i < 2048; i = i + 1) begin
            @(posedge clk);
            if (word_valid) begin
                for (b = 0; b < 4; b = b + 1) begin
                    if (word[b*8 +: 8] !== exp[7:0]) begin
                        $display("FAIL byte %0d got %02x exp %02x word=%08x",
                                 got_bytes, word[b*8 +: 8], exp[7:0], word);
                        errors = errors + 1;
                    end
                    if (prev >= 0 && word[b*8 +: 8] !== ((prev + 1) & 8'hff)) begin
                        if (((word[b*8 +: 8] - prev) & 8'hff) == 5)
                            skip4 = skip4 + 1;
                    end
                    prev = word[b*8 +: 8];
                    exp  = (exp + 1) & 32'hff;
                    got_bytes = got_bytes + 1;
                end
            end
        end
        if (got_bytes < 256) begin
            $display("FAIL short stream %0d bytes", got_bytes);
            errors = errors + 1;
        end
        if (skip4 != 0) begin
            $display("FAIL skip-4 count=%0d (live 38-3b / D2 stuck)", skip4);
            errors = errors + 1;
        end
        if (errors == 0)
            $display("PASS tb_pvla_pack8_counter bytes=%0d wrapping 00 01 02 03",
                     got_bytes);
        else
            $display("FAIL tb_pvla_pack8_counter errors=%0d bytes=%0d skip4=%0d",
                     errors, got_bytes, skip4);
        $finish;
    end
endmodule
