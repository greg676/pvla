`timescale 1ns / 1ps
// End-to-end simulation of runtime mode switching in pvla_capture:
//   1. 8-bit @ 200 MS/s (width_mode=0, rate_div=0) triggered on 0x5A
//   2. 4-bit @ 400 MS/s (width_mode=1, rate_div=0) triggered on odd nibble 0xB
//   3. 16-bit @ 100 MS/s (width_mode=2, rate_div=0) triggered on 16-bit 0x0123
//   4. 16-bit @ 10 MS/s  (width_mode=2, rate_div=3) immediate capture
module tb_pvla_runtime_modes;
    reg clk100 = 0;
    reg clk200 = 0;
    reg clk400 = 0;
    reg rst    = 1;

    // Exact phase-aligned MMCM clocks: 400/200/100 MHz
    always #1.25 clk400 = ~clk400;
    always @(posedge clk400) clk200 <= ~clk200;
    always @(posedge clk200) clk100 <= ~clk100;

    wire [31:0] ft_data;
    wire [3:0]  ft_be;
    reg         rxf_n = 1'b1;
    reg         txe_n = 1'b0;
    wire        ft_oe, ft_rd, ft_wr;

    reg  [31:0] host_word = 32'd0;
    reg  [31:0] inq [0:8191];
    integer     inq_w = 0;
    integer     inq_r = 0;

    always @(negedge clk100) begin
        if (!rst && (ft_wr === 1'b0) && (^ft_data !== 1'bx)) begin
            inq[inq_w[12:0]] <= ft_data;
            inq_w <= inq_w + 1;
        end
    end

    assign ft_data = (ft_oe === 1'b0) ? host_word : 32'bz;
    assign ft_be   = (ft_oe === 1'b0) ? 4'hF      : 4'bz;

    pvla_capture #(
        .C_PHY             (0),
        .C_HAS_AXI         (0),
        .C_NUM_CH          (8),
        .C_SAMPLE_MHZ      (200),
        .C_SAMPLE_DIV      (1),
        .C_INPUT_PATH      (0),
        .C_PAD_MODE        (0),
        .C_PRETRIG_SAMPLES (65536),
        .C_PRETRIG_BRAM    (4),
        .C_TRIG_STAGES     (4),
        .C_DEFAULT_POST    (2048),
        .C_DEFAULT_SOURCE  (2'd0)
    ) dut (
        .cap_clk         (clk100),
        .cap_rst         (rst),
        .samp_clk        (clk200),
        .samp_rst        (rst),
        .clk100          (clk100),
        .clk200          (clk200),
        .clk400          (clk400),
        .mmcm_locked     (1'b1),
        .probe_i         (8'd0),
        .cmd_valid       (1'b0),
        .cmd_data        (32'd0),
        .ft_data         (ft_data),
        .ft_be           (ft_be),
        .ft_rxf          (rxf_n),
        .ft_txe          (txe_n),
        .ft_oe           (ft_oe),
        .ft_rd           (ft_rd),
        .ft_wr           (ft_wr),
        .m_axis_tdata    (),
        .m_axis_tvalid   (),
        .m_axis_tready   (1'b1),
        .m_axis_tlast    (),
        .overflow_sticky (),
        .fifo_empty      (),
        .fifo_full       (),
        .tx_active       (),
        .source_sel      (),
        .armed           (),
        .triggered       (),
        .cap_done        (),
        .overflow_cnt    (),
        .drop_cnt        ()
    );

    integer fail = 0;

    task tick;
        begin
            @(posedge clk100);
            #0.1;
        end
    endtask

    task host_out(input [31:0] w);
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

    task pop_block(input integer nwords);
        integer t;
        begin
            t = 0;
            while ((inq_w - inq_r < nwords) && (t < 100000)) begin
                tick;
                t = t + 1;
            end
            if (inq_w - inq_r < nwords) begin
                $display("FAIL timeout waiting for %0d IN words (got %0d)", nwords, inq_w - inq_r);
                fail = fail + 1;
            end
        end
    endtask

    reg [31:0] dump [0:1023];
    reg [31:0] st0, st3;

    task read_dump_1024;
        integer k;
        begin
            pop_block(1024);
            repeat (20) tick;
            for (k = 0; k < 1024; k = k + 1) begin
                dump[k] = inq[inq_r[12:0]];
                inq_r = inq_r + 1;
            end
            inq_r = inq_w;
        end
    endtask

    task do_query(output [31:0] w0, output [31:0] w3);
        integer k;
        begin
            host_out(32'h5000_0002);
            pop_block(1024);
            repeat (20) tick;
            w0 = inq[inq_r[12:0]];
            w3 = inq[(inq_r + 3) & 13'h1FFF];
            inq_r = inq_w;
        end
    endtask

    integer i, k, breaks;
    reg [15:0] s_prev, s_cur;
    reg [7:0]  b_prev, b_cur;
    reg [3:0]  n_prev, n_cur;

    initial begin
        repeat (10) tick;
        rst = 0;
        repeat (10) tick;

        // ── TEST 1: 8-bit @ 200 MS/s, trigger on D0..D7 == 0x5A ──
        host_out({8'h50, 3'd1, 1'b0, 2'd0, 2'd0, 8'd50, 8'h03});
        host_out(32'd128);
        host_out(32'd128);
        host_out({16'h00FF, 16'h005A});
        host_out(32'h0000_0000);
        host_out(32'h0000_0000);
        repeat (12) tick;
        host_out(32'h5032_5A01);
        read_dump_1024;
        breaks = 0;
        for (i = 0; i < 65; i = i + 1) begin
            for (k = 0; k < 4; k = k + 1) begin
                b_cur = (dump[i] >> (k * 8)) & 8'hFF;
                if (i > 0 || k > 0)
                    if (b_cur !== ((b_prev + 8'd1) & 8'hFF)) breaks = breaks + 1;
                b_prev = b_cur;
            end
        end
        do_query(st0, st3);
        b_cur = (dump[st3 >> 2] >> ((st3 & 3) * 8)) & 8'hFF;
        $display("TEST1 8-bit@200: breaks=%0d st0=0x%08x trig_idx=%0d sample@trig=0x%02x (want 0x5a)",
                 breaks, st0, st3, b_cur);
        if (breaks != 0 || b_cur !== 8'h5A || ((st0 >> 4) & 2'd3) !== 2'd0) begin
            $display("FAIL TEST1");
            fail = fail + 1;
        end

        // ── TEST 2: 4-bit @ 400 MS/s, trigger on odd nibble D0..D3 == 4'hB ──
        host_out({8'h50, 3'd1, 1'b0, 2'd0, 2'd1, 8'd50, 8'h03});
        host_out(32'd256);
        host_out(32'd256);
        host_out({16'h000F, 16'h000B});
        host_out(32'h0000_0000);
        host_out(32'h0000_0000);
        repeat (12) tick;
        host_out(32'h5032_0B01);
        read_dump_1024;
        breaks = 0;
        for (i = 0; i < 65; i = i + 1) begin
            for (k = 0; k < 8; k = k + 1) begin
                n_cur = (dump[i] >> (k * 4)) & 4'hF;
                if (i > 0 || k > 0)
                    if (n_cur !== ((n_prev + 4'd1) & 4'hF)) breaks = breaks + 1;
                n_prev = n_cur;
            end
        end
        do_query(st0, st3);
        n_cur = (dump[st3 >> 3] >> ((st3 & 7) * 4)) & 4'hF;
        $display("TEST2 4-bit@400: breaks=%0d st0=0x%08x trig_idx=%0d sample@trig=0x%x (want 0xb)",
                 breaks, st0, st3, n_cur);
        if (breaks != 0 || n_cur !== 4'hB || ((st0 >> 4) & 2'd3) !== 2'd1) begin
            $display("FAIL TEST2");
            fail = fail + 1;
        end

        // ── TEST 3: 16-bit @ 100 MS/s, trigger on 16-bit value 0x0123 (uses D8!) ──
        host_out({8'h50, 3'd1, 1'b0, 2'd0, 2'd2, 8'd50, 8'h03});
        host_out(32'd64);
        host_out(32'd64);
        host_out({16'hFFFF, 16'h0123});
        host_out(32'h0000_0000);
        host_out(32'h0000_0000);
        repeat (12) tick;
        host_out(32'h5032_2301);
        read_dump_1024;
        breaks = 0;
        for (i = 0; i < 65; i = i + 1) begin
            for (k = 0; k < 2; k = k + 1) begin
                s_cur = (dump[i] >> (k * 16)) & 16'hFFFF;
                if (i > 0 || k > 0)
                    if (s_cur !== ((s_prev + 16'd1) & 16'hFFFF)) breaks = breaks + 1;
                s_prev = s_cur;
            end
        end
        do_query(st0, st3);
        s_cur = (dump[st3 >> 1] >> ((st3 & 1) * 16)) & 16'hFFFF;
        $display("TEST3 16-bit@100: breaks=%0d st0=0x%08x trig_idx=%0d sample@trig=0x%04x (want 0x0123)",
                 breaks, st0, st3, s_cur);
        if (breaks != 0 || s_cur !== 16'h0123 || ((st0 >> 4) & 2'd3) !== 2'd2) begin
            $display("FAIL TEST3");
            fail = fail + 1;
        end

        // ── TEST 4: 16-bit @ 10 MS/s (rate_div=3), immediate capture ──
        host_out({8'h50, 3'd0, 1'b1, 2'd3, 2'd2, 8'd0, 8'h03});
        host_out(32'd0);
        host_out(32'd64);
        repeat (12) tick;
        host_out(32'h5000_0001);
        read_dump_1024;
        breaks = 0;
        for (i = 0; i < 33; i = i + 1) begin
            for (k = 0; k < 2; k = k + 1) begin
                s_cur = (dump[i] >> (k * 16)) & 16'hFFFF;
                if (i > 0 || k > 0)
                    if (s_cur !== ((s_prev + 16'd1) & 16'hFFFF)) breaks = breaks + 1;
                s_prev = s_cur;
            end
        end
        do_query(st0, st3);
        $display("TEST4 16-bit@10: breaks=%0d st0=0x%08x trig_idx=%0d rate_div=%0d",
                 breaks, st0, st3, (st0 >> 6) & 2'd3);
        if (breaks != 0 || st3 != 0 || ((st0 >> 6) & 2'd3) !== 2'd3) begin
            $display("FAIL TEST4");
            fail = fail + 1;
        end

        if (fail == 0)
            $display("PASS tb_pvla_runtime_modes (4/4 modes verified)");
        else
            $display("FAIL tb_pvla_runtime_modes (%0d failures)", fail);
        $finish;
    end
endmodule
