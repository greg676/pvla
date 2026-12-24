`timescale 1ns / 1ps
// One-shot 8-bit lock + bidir FT601: no WR until ARM, one 4 KiB dump,
// HOLD, QUERY, one status word, HOLD again. Counter 00 01 02 … locks 0x54.
module tb_la_hard_trig;
    localparam [7:0] MAGIC = 8'h50;
    localparam [7:0] ARM   = 8'h01;
    localparam [7:0] QUERY = 8'h02;
    localparam [7:0] PAT   = 8'h54;
    localparam [7:0] PCT   = 8'd50;

    reg         ft_clk = 1'b0;
    reg         rst = 1'b1;
    reg         rxf_n = 1'b1;
    reg [31:0]  host_word = 32'd0;
    wire [31:0] ft_data;
    wire [3:0]  ft_be;
    wire        ft_oe, ft_rd, ft_wr;
    wire        overflow_sticky, fifo_empty, tx_active, armed, locked;
    integer     errors = 0;
    integer     wr_before = 0;
    integer     dump_n = 0;
    integer     status_n = 0;
    integer     wr_after = 0;
    integer     i;
    integer     b;
    reg [31:0]  exp;
    reg [31:0]  status;
    reg         saw_54;
    reg         collect_status = 1'b0;

    assign ft_data = (ft_oe === 1'b0) ? host_word : 32'bz;
    assign ft_be   = (ft_oe === 1'b0) ? 4'hF     : 4'bz;

    la_capture_core u_core (
        .ft_clk          (ft_clk),
        .rst             (rst),
        .ft_data         (ft_data),
        .ft_be           (ft_be),
        .ft_rxf          (rxf_n),
        .ft_txe          (1'b0),
        .ft_oe           (ft_oe),
        .ft_rd           (ft_rd),
        .ft_wr           (ft_wr),
        .overflow_sticky (overflow_sticky),
        .fifo_empty      (fifo_empty),
        .tx_active       (tx_active),
        .source_sel      (),
        .armed           (armed),
        .locked          (locked)
    );

    always #5 ft_clk = ~ft_clk;

    always @(posedge ft_clk) begin
        if (collect_status && (ft_wr === 1'b0) && (status_n == 0)) begin
            status = ft_data;
            status_n = status_n + 1;
        end
    end

    task host_out;
        input [31:0] w;
        integer k;
        begin
            host_word = w;
            rxf_n = 1'b0;
            k = 0;
            while ((ft_oe !== 1'b0) && (k < 64)) begin
                @(posedge ft_clk);
                k = k + 1;
            end
            if (ft_oe !== 1'b0) begin
                $display("FAIL host OUT never saw OE for 0x%08x", w);
                errors = errors + 1;
            end
            k = 0;
            while ((ft_rd !== 1'b0) && (k < 16)) begin
                @(posedge ft_clk);
                k = k + 1;
            end
            repeat (4) @(posedge ft_clk);
            rxf_n = 1'b1;
            repeat (4) @(posedge ft_clk);
        end
    endtask

    initial begin
        repeat (8) @(posedge ft_clk);
        rst <= 1'b0;
        wr_before = 0;
        for (i = 0; i < 2000; i = i + 1) begin
            @(posedge ft_clk);
            if (!rst && ft_wr === 1'b0)
                wr_before = wr_before + 1;
        end
        if (wr_before != 0) begin
            $display("FAIL TX-forever: %0d WR pulses before ARM", wr_before);
            errors = errors + 1;
        end

        host_out({MAGIC, PCT, PAT, ARM});

        dump_n = 0;
        saw_54 = 1'b0;
        i = 0;
        while ((i < 12000) && (dump_n < 1024)) begin
            @(posedge ft_clk);
            i = i + 1;
            if (ft_wr === 1'b0) begin
                b = dump_n * 4;
                exp = {b[7:0]+8'd3, b[7:0]+8'd2, b[7:0]+8'd1, b[7:0]};
                if (ft_data !== exp) begin
                    if (errors < 8)
                        $display("FAIL dump n=%0d pad=0x%08x exp=0x%08x",
                                 dump_n, ft_data, exp);
                    errors = errors + 1;
                end
                if (ft_data[7:0] == PAT || ft_data[15:8] == PAT ||
                    ft_data[23:16] == PAT || ft_data[31:24] == PAT)
                    saw_54 = 1'b1;
                dump_n = dump_n + 1;
            end
        end
        if (dump_n != 1024) begin
            $display("FAIL dump words=%0d (want 1024)", dump_n);
            errors = errors + 1;
        end
        if (!saw_54) begin
            $display("FAIL dump missing pattern 0x54");
            errors = errors + 1;
        end

        wr_after = 0;
        for (i = 0; i < 256; i = i + 1) begin
            @(posedge ft_clk);
            if (ft_wr === 1'b0)
                wr_after = wr_after + 1;
        end
        if (wr_after != 0) begin
            $display("FAIL WR not held after 4 KiB (%0d pulses)", wr_after);
            errors = errors + 1;
        end

        status_n = 0;
        status = 32'd0;
        collect_status = 1'b1;
        host_out({MAGIC, PCT, PAT, QUERY});
        i = 0;
        while ((i < 64) && (status_n < 1)) begin
            @(posedge ft_clk);
            i = i + 1;
        end
        collect_status = 1'b0;
        if (status_n != 1) begin
            $display("FAIL status words=%0d (want 1)", status_n);
            errors = errors + 1;
        end
        if (status[0] !== 1'b1) begin
            $display("FAIL status.locked=0 word=0x%08x", status);
            errors = errors + 1;
        end
        if (status[15:8] !== PAT) begin
            $display("FAIL status.pattern=0x%02x", status[15:8]);
            errors = errors + 1;
        end
        if (status[31:16] !== {8'd0, PAT}) begin
            $display("FAIL status.lock_index=%0d want 0x54", status[31:16]);
            errors = errors + 1;
        end
        if (!locked) begin
            $display("FAIL core locked pin still 0");
            errors = errors + 1;
        end

        wr_after = 0;
        for (i = 0; i < 256; i = i + 1) begin
            @(posedge ft_clk);
            if (ft_wr === 1'b0)
                wr_after = wr_after + 1;
        end
        if (wr_after != 0) begin
            $display("FAIL WR not held after status (%0d pulses)", wr_after);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS tb_la_hard_trig lock=0x54 one-shot 4 KiB + status");
        else
            $display("FAIL tb_la_hard_trig errors=%0d", errors);
        $finish;
    end
endmodule
