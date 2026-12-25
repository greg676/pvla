`timescale 1ns / 1ps
// Circular pre-trigger BRAM: wraparound, trigger position, overflow,
// clean freeze then dump of the captured window.
module tb_pvla_pretrig_bram;
    localparam integer DEPTH = 16;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         arm = 1'b0;
    reg         abort = 1'b0;
    reg         wr_en = 1'b0;
    reg  [31:0] wr_data = 32'd0;
    reg         trig_hit = 1'b0;
    reg  [31:0] trig_index = 32'd0;
    reg  [15:0] pre_words = 16'd4;
    reg  [15:0] post_words = 16'd3;
    reg         rd_en = 1'b0;
    reg         dump_req = 1'b0;
    wire [31:0] rd_data;
    wire        rd_valid;
    wire        capture_done;
    wire        frozen;
    wire [31:0] trig_index_o;
    wire [31:0] window_words;
    wire [31:0] trig_word_off;
    wire [31:0] overflow_cnt;
    wire [31:0] drop_cnt;
    wire [31:0] wrap_cnt;
    wire        overflow_sticky;
    integer     errors = 0;
    integer     i;
    integer     got_n;
    reg  [31:0] dump [0:31];

    always #5 clk = ~clk;

    pvla_pretrig_bram #(
        .C_PRETRIG_BRAM (4),
        .C_DEPTH_WORDS  (DEPTH)
    ) u_bram (
        .wr_clk          (clk),
        .wr_rst          (rst),
        .arm             (arm),
        .abort           (abort),
        .wr_en           (wr_en),
        .wr_data         (wr_data),
        .trig_hit        (trig_hit),
        .trig_index      (trig_index),
        .pre_words       (pre_words),
        .post_words      (post_words),
        .samp_per_word   (4'd4),
        .rd_clk          (clk),
        .rd_rst          (rst),
        .rd_en           (rd_en),
        .rd_data         (rd_data),
        .rd_valid        (rd_valid),
        .dump_req        (dump_req),
        .capture_done    (capture_done),
        .frozen          (frozen),
        .trig_index_o    (trig_index_o),
        .window_words    (window_words),
        .trig_word_off   (trig_word_off),
        .overflow_cnt    (overflow_cnt),
        .drop_cnt        (drop_cnt),
        .wrap_cnt        (wrap_cnt),
        .overflow_sticky (overflow_sticky)
    );

    task tick;
        begin
            @(posedge clk);
            #0.1;
        end
    endtask

    task push;
        input [31:0] w;
        input        trig;
        input [31:0] tidx;
        begin
            wr_en      <= 1'b1;
            wr_data    <= w;
            trig_hit   <= trig;
            trig_index <= tidx;
            tick;
            wr_en      <= 1'b0;
            trig_hit   <= 1'b0;
        end
    endtask

    initial begin
        tick; tick;
        rst <= 1'b0;
        tick;
        arm <= 1'b1;
        tick;
        arm <= 1'b0;

        // Fill past depth so the circular buffer wraps, then trigger.
        for (i = 0; i < 20; i = i + 1)
            push(32'hA000_0000 + i, 1'b0, 32'd0);
        if (wrap_cnt == 0) begin
            $display("FAIL expected wraparound wrap_cnt=%0d", wrap_cnt);
            errors = errors + 1;
        end

        // Trigger on word 20, then 3 post words.
        push(32'hA000_0014, 1'b1, 32'd80);
        push(32'hA000_0015, 1'b0, 32'd0);
        push(32'hA000_0016, 1'b0, 32'd0);
        push(32'hA000_0017, 1'b0, 32'd0);
        tick; tick; tick; tick; tick; tick;
        if (!capture_done || !frozen) begin
            $display("FAIL capture did not freeze done=%0d frozen=%0d",
                     capture_done, frozen);
            errors = errors + 1;
        end
        // Buffer-relative: 4 pre words * 4 samples + lane 0 of index 80.
        if (trig_index_o !== 32'd16) begin
            $display("FAIL trig_index_o=%0d (want buffer offset 16)", trig_index_o);
            errors = errors + 1;
        end
        if (window_words !== 32'd8) begin
            $display("FAIL window_words=%0d (want 4 pre + trig + 3 post)",
                     window_words);
            errors = errors + 1;
        end
        if (trig_word_off !== 32'd4) begin
            $display("FAIL trig_word_off=%0d", trig_word_off);
            errors = errors + 1;
        end

        // Writes after freeze count as overflow / drop.
        push(32'hDEAD_BEEF, 1'b0, 32'd0);
        tick;
        if (!overflow_sticky || overflow_cnt == 0 || drop_cnt == 0) begin
            $display("FAIL overflow sticky=%0d cnt=%0d drop=%0d",
                     overflow_sticky, overflow_cnt, drop_cnt);
            errors = errors + 1;
        end

        dump_req <= 1'b1;
        tick; tick; tick; tick; tick; tick;
        got_n = 0;
        for (i = 0; i < 16; i = i + 1) begin
            rd_en <= 1'b1;
            tick;
            if (rd_valid) begin
                dump[got_n] = rd_data;
                got_n = got_n + 1;
            end
        end
        rd_en <= 1'b0;
        dump_req <= 1'b0;
        if (got_n != 8) begin
            $display("FAIL dump count %0d", got_n);
            errors = errors + 1;
        end else begin
            // Words 16..23 after wrap of 16: trigger at 20, pre 4 → 16..23.
            if (dump[0] !== 32'hA000_0010 || dump[4] !== 32'hA000_0014 ||
                dump[7] !== 32'hA000_0017) begin
                $display("FAIL dump window %h %h %h", dump[0], dump[4], dump[7]);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("PASS tb_pvla_pretrig_bram");
        else
            $display("FAIL tb_pvla_pretrig_bram errors=%0d", errors);
        $finish;
    end
endmodule
