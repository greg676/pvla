`timescale 1ns / 1ps
// One-shot dumps: ARM → 4 KiB WR → HOLD → QUERY → 1 status word → ARM again.
// Packed counter stays consecutive across re-ARM (gated, not reset).
// Dual-BRAM must match the 1024-word WR cadence (no mid-burst bubble).
module tb_la_capture_data;
    localparam integer BURSTS = 8;
    localparam integer WANT   = BURSTS * 1024;
    localparam [7:0]   MAGIC  = 8'h50;
    localparam [31:0]  ARM_CMD   = {MAGIC, 8'd50, 8'h00, 8'h01};
    localparam [31:0]  QUERY_CMD = {MAGIC, 8'd50, 8'h00, 8'h02};

    reg         ft_clk = 1'b0;
    reg         rst = 1'b1;
    reg         rxf_n = 1'b1;
    reg [31:0]  host_word = 32'd0;
    wire [31:0] ft_data;
    wire [3:0]  ft_be;
    wire        ft_oe, ft_rd, ft_wr;
    integer     errors = 0;
    integer     got_n = 0;
    integer     i;
    integer     k;
    integer     b;
    integer     wr_low = 0;
    integer     wr_high = 0;
    integer     mid_bubbles = 0;
    integer     burst_pos = 0;
    integer     seen_wr = 0;
    integer     burst;
    integer     status_n;
    reg         collect_status = 1'b0;
    reg [31:0]  exp;
    reg [31:0]  data_d;
    reg         wr_d;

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
        .overflow_sticky (),
        .fifo_empty      (),
        .tx_active       (),
        .source_sel      (),
        .armed           (),
        .locked          ()
    );

    always #5 ft_clk = ~ft_clk;

    always @(posedge ft_clk) begin
        data_d <= ft_data;
        wr_d   <= ft_wr;
        if (collect_status && (ft_wr === 1'b0) && (status_n == 0))
            status_n = status_n + 1;
    end

    task host_out;
        input [31:0] w;
        begin
            host_word = w;
            rxf_n = 1'b0;
            k = 0;
            while ((ft_oe !== 1'b0) && (k < 64)) begin
                @(posedge ft_clk);
                k = k + 1;
            end
            if (ft_oe !== 1'b0) begin
                $display("FAIL host OUT never saw OE");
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
        i = 0;
        for (burst = 0; burst < BURSTS; burst = burst + 1) begin
            host_out(ARM_CMD);
            seen_wr = 0;
            burst_pos = 0;
            k = 0;
            while ((k < 12000) && (burst_pos < 1024)) begin
                @(posedge ft_clk);
                k = k + 1;
                i = i + 1;
                if (ft_wr === 1'b0) begin
                    wr_low = wr_low + 1;
                    b = got_n * 4;
                    exp = {b[7:0]+8'd3, b[7:0]+8'd2, b[7:0]+8'd1, b[7:0]};
                    if (ft_data !== exp && data_d !== exp) begin
                        if (errors < 12)
                            $display("FAIL n=%0d pad=0x%08x dly=0x%08x exp=0x%08x",
                                     got_n, ft_data, data_d, exp);
                        errors = errors + 1;
                    end
                    got_n = got_n + 1;
                    burst_pos = burst_pos + 1;
                    seen_wr = 1;
                end else begin
                    wr_high = wr_high + 1;
                    if (seen_wr && burst_pos != 0 && burst_pos != 1024) begin
                        mid_bubbles = mid_bubbles + 1;
                        if (mid_bubbles <= 8)
                            $display("FAIL mid-burst WR bubble at n=%0d pos=%0d",
                                     got_n, burst_pos);
                    end
                end
            end
            if (burst_pos != 1024) begin
                $display("FAIL burst %0d short %0d", burst, burst_pos);
                errors = errors + 1;
            end
            status_n = 0;
            collect_status = 1'b1;
            host_out(QUERY_CMD);
            k = 0;
            while ((k < 64) && (status_n < 1)) begin
                @(posedge ft_clk);
                k = k + 1;
            end
            collect_status = 1'b0;
            if (status_n != 1) begin
                $display("FAIL burst %0d missing status IN", burst);
                errors = errors + 1;
            end
        end
        $display("tb_la_capture_data got=%0d wr_low=%0d wr_high=%0d mid_bubbles=%0d errors=%0d",
                 got_n, wr_low, wr_high, mid_bubbles, errors);
        if (got_n < WANT) begin
            $display("FAIL short dump %0d < %0d", got_n, WANT);
            errors = errors + 1;
        end
        if (mid_bubbles != 0) begin
            $display("FAIL PHY WR bubbles mid 4 KiB burst");
            errors = errors + 1;
        end
        if (got_n >= WANT && errors == 0)
            $display("PASS tb_la_capture_data");
        else
            $display("FAIL tb_la_capture_data");
        $finish;
    end
endmodule
