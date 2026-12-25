`timescale 1ns / 1ps
// Back-to-back ARM -> dump -> QUERY and ABORT -> ARM -> dump -> QUERY.
// Sample dumps must contain only packed counter words. Status is QUERY-only.
module tb_pvla_capture_repeat;
    localparam [31:0] MAGIC = 32'h5000_0000;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    wire [31:0] ft_data;
    wire [3:0]  ft_be;
    reg         rxf_n = 1'b1;
    reg         txe_n = 1'b0;
    wire        ft_oe, ft_rd, ft_wr;
    integer     errors = 0;
    integer     i, cyc;
    integer     dump_n;
    reg  [31:0] host_word;
    reg         host_drive;
    reg  [31:0] dump [0:63];
    reg  [31:0] status [0:3];
    reg  [31:0] inq [0:255];
    integer     inq_w = 0;
    integer     inq_r = 0;

    always @(negedge clk) begin
        if (!rst && (ft_wr === 1'b0) && (^ft_data !== 1'bx)) begin
            inq[inq_w[7:0]] <= ft_data;
            inq_w <= inq_w + 1;
        end
    end

    assign ft_data = (ft_oe === 1'b0) ? host_word : 32'bz;
    assign ft_be   = (ft_oe === 1'b0) ? 4'hF      : 4'bz;

    always #5 clk = ~clk;

    pvla_capture #(
        .C_PHY             (0),
        .C_HAS_AXI         (0),
        .C_NUM_CH          (8),
        .C_SAMPLE_DIV      (1),
        .C_PAD_MODE        (0),
        .C_PRETRIG_SAMPLES (16),
        .C_PRETRIG_BRAM    (4),
        .C_TRIG_STAGES     (4),
        .C_DEFAULT_POST    (16),
        .C_DEFAULT_SOURCE  (2'd0)
    ) u_cap (
        .cap_clk         (clk),
        .cap_rst         (rst),
        .samp_clk        (clk),
        .samp_rst        (rst),
        .clk100          (clk),
        .clk200          (clk),
        .clk400          (clk),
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
            rxf_n     = 1'b0;
            t = 0;
            while ((ft_oe !== 1'b0) && (t < 80)) begin
                tick;
                t = t + 1;
            end
            if (ft_oe !== 1'b0) begin
                $display("FAIL host OUT never saw OE for 0x%08x", w);
                errors = errors + 1;
            end
            t = 0;
            while ((ft_rd !== 1'b0) && (t < 40)) begin
                tick;
                t = t + 1;
            end
            repeat (4) tick;
            rxf_n = 1'b1;
            repeat (8) tick;
        end
    endtask

    task host_in_word;
        output [31:0] w;
        integer t;
        begin
            t = 0;
            while ((inq_r == inq_w) && (t < 20000)) begin
                tick;
                t = t + 1;
            end
            if (inq_r == inq_w) begin
                $display("FAIL timeout waiting for FT601 WR");
                errors = errors + 1;
                w = 32'hxxxx_xxxx;
            end else begin
                w = inq[inq_r[7:0]];
                inq_r = inq_r + 1;
            end
        end
    endtask

    task cfg_immediate;
        begin
            host_out(32'h5000_0003); // n_stages=0 -> immediate
            host_out(32'd16);
            host_out(32'd16);
        end
    endtask

    task read_dump;
        input integer nwords;
        integer k;
        integer idle;
        begin
            dump_n = 0;
            idle = 0;
            // Immediate captures can clamp the window below the CFG max.
            while ((dump_n < nwords) && (idle < 4000)) begin
                if (inq_r != inq_w) begin
                    dump[dump_n] = inq[inq_r[7:0]];
                    inq_r = inq_r + 1;
                    dump_n = dump_n + 1;
                    idle = 0;
                end else begin
                    tick;
                    idle = idle + 1;
                end
            end
            if (dump_n < 5) begin
                $display("FAIL dump too short %0d", dump_n);
                errors = errors + 1;
            end
        end
    endtask

    task read_status;
        integer k;
        begin
            host_out(cmd(8'h02));
            for (k = 0; k < 4; k = k + 1)
                host_in_word(status[k]);
        end
    endtask

    task check_dump_samples;
        input integer nwords;
        integer k;
        begin
            for (k = 0; k < nwords; k = k + 1) begin
                if (^dump[k] === 1'bx) begin
                    $display("FAIL dump[%0d] is X", k);
                    errors = errors + 1;
                end else if ((dump[k][7:0] + 8'd1) != dump[k][15:8]) begin
                    $display("FAIL dump[%0d]=%08x is not packed samples", k, dump[k]);
                    errors = errors + 1;
                end
            end
        end
    endtask

    initial begin
        repeat (8) tick;
        rst <= 1'b0;
        repeat (16) tick;

        cfg_immediate;
        repeat (20) tick;

        // Three back-to-back ARM -> dump -> QUERY cycles.
        for (i = 0; i < 3; i = i + 1) begin
            host_out(cmd(8'h01));
            // Immediate 16+1+16 samples, 8 ch -> 9 words. Read 9.
            read_dump(16);
            check_dump_samples(dump_n);
            // A stray status word would still be sitting on IN. QUERY
            // must be what produces the 4 status words.
            read_status;
            if (^status[0] === 1'bx) begin
                $display("FAIL cycle %0d QUERY status timeout", i);
                errors = errors + 1;
            end
            if (status[0] === dump[0]) begin
                $display("FAIL cycle %0d status equals dump word", i);
                errors = errors + 1;
            end
            $display("cycle %0d dump0=%08x status0=%08x", i, dump[0], status[0]);
        end

        // ABORT mid-capture, then ARM again.
        host_out(cmd(8'h01));
        repeat (20) tick;
        host_out(cmd(8'h00));
        repeat (20) tick;
        host_out(cmd(8'h01));
        read_dump(16);
        check_dump_samples(dump_n);
        read_status;
        $display("abort-recover dump0=%08x status0=%08x", dump[0], status[0]);

        if (errors == 0)
            $display("PASS tb_pvla_capture_repeat");
        else begin
            $display("FAIL tb_pvla_capture_repeat errors=%0d", errors);
            $fatal;
        end
        $finish;
    end
endmodule
