`timescale 1ns / 1ps
// 4ch packer + wrapping nibble counter. USB words must be dense
// 0x76543210, 0xFEDCBA98, ... with no dropped nibble.
module tb_pvla_pack4_counter;
    reg         clk = 1'b0;
    reg         rst = 1'b1;
    wire [3:0]  sample;
    wire        sample_valid;
    wire        sample_ready;
    wire [31:0] word;
    wire        word_valid;
    integer     i;
    integer     errors = 0;
    integer     got_words = 0;
    integer     exp_n;
    integer     n;
    reg  [31:0] exp_word;

    always #1.25 clk = ~clk; // 400 MHz sample clock

    pvla_internal_src #(.C_NUM_CH(4)) u_src (
        .clk          (clk),
        .rst          (rst),
        .ce           (!rst && sample_ready),
        .src          (2'd0),
        .probe_i      (4'd0),
        .sample_o     (sample),
        .sample_valid (sample_valid)
    );

    pvla_word_packer #(.C_NUM_CH(4)) u_pack (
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
        exp_n = 0;
        repeat (8) @(posedge clk);
        rst <= 1'b0;
        for (i = 0; i < 4096; i = i + 1) begin
            @(posedge clk);
            if (word_valid) begin
                exp_word = 32'h0;
                for (n = 0; n < 8; n = n + 1)
                    exp_word[n*4 +: 4] = exp_n[3:0] + n[3:0];
                if (word !== exp_word) begin
                    $display("FAIL word %0d got %08x exp %08x", got_words, word, exp_word);
                    errors = errors + 1;
                end
                exp_n = (exp_n + 8) & 32'hf;
                got_words = got_words + 1;
            end
        end
        if (got_words < 64) begin
            $display("FAIL short stream %0d words", got_words);
            errors = errors + 1;
        end
        if (errors == 0)
            $display("PASS tb_pvla_pack4_counter words=%0d", got_words);
        else
            $display("FAIL tb_pvla_pack4_counter errors=%0d words=%0d", errors, got_words);
        $finish;
    end
endmodule
