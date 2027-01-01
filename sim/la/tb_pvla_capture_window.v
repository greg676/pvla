`timescale 1ns / 1ps
// Exact window dumps: 256 B, 4096 B, default 18436 B, plus a wrapped
// pre-trigger buffer. QUERY status follows with the buffer-relative index.
//
// Since the 4 KiB FT601 block-framing fix, every dump tail and every
// 16-byte QUERY status reply is followed by zero pad words up to the next
// 4 KiB boundary plus two pipeline words, and the FPGA does not accept host
// OUT commands while it pads. After each payload the host model waits for
// the padded block to finish and drops the zero padding, as the pvla
// driver does.
module tb_pvla_capture_window;
    localparam [31:0] MAGIC = 32'h5000_0000;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    wire [31:0] ft_data;
    wire [3:0]  ft_be;
    reg         rxf_n = 1'b1;
    reg         txe_n = 1'b0;
    wire        ft_oe, ft_rd, ft_wr;
    integer     errors = 0;
    integer     dump_n = 0;
    integer     idle;
    reg  [31:0] host_word;
    reg  [31:0] first_w, last_w, status0, status3;
    reg  [31:0] inq [0:32767];
    integer     inq_w = 0;
    integer     inq_r = 0;

    always @(negedge clk) begin
        if (!rst && (ft_wr === 1'b0) && (^ft_data !== 1'bx)) begin
            inq[inq_w[14:0]] <= ft_data;
            inq_w <= inq_w + 1;
        end
    end

    assign ft_data = (ft_oe === 1'b0) ? host_word : 32'bz;
    assign ft_be   = (ft_oe === 1'b0) ? 4'hF      : 4'bz;
    always #5 clk = ~clk;

    pvla_capture #(
        .C_NUM_CH          (8),
        .C_PAD_MODE        (0),
        .C_PRETRIG_SAMPLES (16),
        .C_PRETRIG_BRAM    (16),
        .C_DEFAULT_POST    (16)
    ) u_cap (
        .cap_clk(clk), .cap_rst(rst), .samp_clk(clk), .samp_rst(rst),
        .clk100(clk), .clk200(clk), .clk400(clk), .mmcm_locked(1'b1),
        .probe_i(8'd0), .cmd_valid(1'b0), .cmd_data(32'd0),
        .ft_data(ft_data), .ft_be(ft_be), .ft_rxf(rxf_n), .ft_txe(txe_n),
        .ft_oe(ft_oe), .ft_rd(ft_rd), .ft_wr(ft_wr),
        .m_axis_tdata(), .m_axis_tvalid(), .m_axis_tready(1'b1), .m_axis_tlast(),
        .overflow_sticky(), .fifo_empty(), .fifo_full(), .tx_active(),
        .source_sel(), .armed(), .triggered(), .cap_done(),
        .overflow_cnt(), .drop_cnt()
    );

    function [31:0] cmd;
        input [7:0] op;
        begin
            cmd = MAGIC | {8'd50, 8'h00, op};
        end
    endfunction

    task tick;
        begin
            @(posedge clk);
            #0.1;
        end
    endtask

    task host_out;
        input [31:0] w;
        integer t;
        begin
            host_word = w;
            rxf_n = 1'b0;
            t = 0;
            while ((ft_oe !== 1'b0) && (t < 80)) begin tick; t = t + 1; end
            t = 0;
            while ((ft_rd !== 1'b0) && (t < 40)) begin tick; t = t + 1; end
            rxf_n = 1'b1;
            repeat (8) tick;
        end
    endtask

    task pop_word;
        output [31:0] w;
        begin
            idle = 0;
            while ((inq_r == inq_w) && (idle < 200000)) begin
                tick;
                idle = idle + 1;
            end
            if (inq_r == inq_w) begin
                $display("FAIL timeout waiting for IN word");
                errors = errors + 1;
                w = 32'hxxxx_xxxx;
            end else begin
                w = inq[inq_r[14:0]];
                inq_r = inq_r + 1;
            end
        end
    endtask


    // Wait until the padded reply block has finished: no new IN word for
    // 64 clocks (the caller has already received the payload).
    task wait_block_done;
        integer quiet;
        integer guard;
        integer seen;
        begin
            quiet = 0;
            guard = 0;
            seen  = inq_w;
            while ((quiet < 64) && (guard < 200000)) begin
                tick;
                guard = guard + 1;
                if (inq_w != seen) begin
                    seen  = inq_w;
                    quiet = 0;
                end else
                    quiet = quiet + 1;
            end
        end
    endtask

    // Drop the zero padding that follows a payload in the finished block.
    task drop_padding;
        input [8*8-1:0] what;
        integer n;
        begin
            wait_block_done;
            n = 0;
            while (inq_r != inq_w) begin
                if (inq[inq_r[14:0]] !== 32'd0) begin
                    $display("FAIL %0s padding word %0d = %08x is not zero",
                             what, n, inq[inq_r[14:0]]);
                    errors = errors + 1;
                end
                inq_r = inq_r + 1;
                n = n + 1;
            end
        end
    endtask

    task cfg_pattern;
        input [31:0] pre;
        input [31:0] post;
        begin
            host_out(32'h5020_3203);
            host_out(pre);
            host_out(post);
            host_out(32'h00FF_0054);
            host_out(32'd0);
            host_out(32'd0);
            repeat (12) tick;
        end
    endtask

    task run_capture;
        input integer want_words;
        input [31:0] want_off;
        integer k;
        reg [31:0] w;
        begin
            dump_n = 0;
            host_out(cmd(8'h01));
            pop_word(first_w);
            dump_n = 1;
            last_w = first_w;
            for (k = 1; k < want_words; k = k + 1) begin
                pop_word(w);
                last_w = w;
                dump_n = dump_n + 1;
            end
            // Drop the dump's 4 KiB block padding. No leftover sample
            // word may precede QUERY status.
            drop_padding("dump");
            if (inq_w != inq_r) begin
                $display("FAIL leftover IN words before QUERY (%0d)", inq_w - inq_r);
                errors = errors + 1;
            end
            host_out(cmd(8'h02));
            pop_word(status0);
            pop_word(w);
            pop_word(w);
            pop_word(status3);
            drop_padding("status");
            if (dump_n != want_words) begin
                $display("FAIL dump words %0d want %0d", dump_n, want_words);
                errors = errors + 1;
            end
            if (status3 !== want_off) begin
                $display("FAIL trigger_index %0d want buffer offset %0d", status3, want_off);
                errors = errors + 1;
            end
            $display("DUMP words=%0d first=%08x last=%08x off=%0d",
                     dump_n, first_w, last_w, status3);
        end
    endtask

    initial begin
        repeat (8) tick;
        rst <= 1'b0;
        repeat (16) tick;

        // 256 B = 64 words. pre=124 post=128 -> 31+1+32 = 64.
        cfg_pattern(32'd124, 32'd128);
        run_capture(64, 32'd124);

        // 4096 B = 1024 words. pre=2044 post=2048 -> 511+1+512 = 1024.
        cfg_pattern(32'd2044, 32'd2048);
        run_capture(1024, 32'd2044);

        // Default window 18436 B = 4609 words. pre=16384 post=2048.
        cfg_pattern(32'd16384, 32'd2048);
        run_capture(4609, 32'd16384);

        // Wrapped buffer: prefill past the 16384-word BRAM, then trigger.
        // pre=65532 samples -> 16383 words, post=8 -> window 16383+1+2.
        cfg_pattern(32'd65532, 32'd8);
        run_capture(16386, 32'd65532);

        // Immediate dump stops at 1 + ceil(post/4) and QUERY stays clean.
        host_out(32'h5010_3203);
        host_out(32'd64);
        host_out(32'd65);
        repeat (12) tick;
        run_capture(18, 32'd0);

        // ABORT then ARM must not leak status into the next dump.
        host_out(cmd(8'h01));
        repeat (30) tick;
        host_out(cmd(8'h00));
        repeat (40) tick;
        inq_r = inq_w;
        cfg_pattern(32'd64, 32'd64);
        run_capture(33, 32'd64);

        if (errors == 0)
            $display("PASS tb_pvla_capture_window");
        else begin
            $display("FAIL tb_pvla_capture_window errors=%0d", errors);
            $fatal;
        end
        $finish;
    end
endmodule
