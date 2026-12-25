`timescale 1ns / 1ps
// 4-stage sequential trigger: levels, rising/falling/both edges,
// pulse-width qualification, stage reset / sequence reset, immediate.
module tb_pvla_seq_trigger;
    localparam integer CH = 8;
    localparam integer ST = 4;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         arm = 1'b0;
    reg         sample_valid = 1'b0;
    reg  [7:0]  sample_i = 8'd0;
    reg  [2:0]  cfg_n_stages = 3'd1;
    reg         cfg_immediate = 1'b0;
    reg  [ST*16-1:0] cfg_level_val = {ST*16{1'b0}};
    reg  [ST*16-1:0] cfg_level_care = {ST*16{1'b0}};
    reg  [ST*32-1:0] cfg_edge_kind = {ST*32{1'b0}};
    reg  [ST*16-1:0] cfg_pulse_min = {ST*16{1'b0}};
    reg  [ST*16-1:0] cfg_pulse_max = {ST*16{1'b0}};
    wire        trig_hit;
    wire [31:0] trig_index;
    wire [2:0]  stage_o;
    wire        seq_reset;
    wire        stage_reset;
    integer     errors = 0;
    integer     i;
    integer     hits;

    always #2.5 clk = ~clk; // 200 MHz sample clock

    pvla_seq_trigger #(.C_NUM_CH(CH), .C_TRIG_STAGES(ST)) u_trig (
        .clk           (clk),
        .rst           (rst),
        .arm           (arm),
        .sample_valid  (sample_valid),
        .sample_i      (sample_i),
        .cfg_n_stages  (cfg_n_stages),
        .cfg_immediate (cfg_immediate),
        .cfg_level_val (cfg_level_val),
        .cfg_level_care(cfg_level_care),
        .cfg_edge_kind (cfg_edge_kind),
        .cfg_pulse_min (cfg_pulse_min),
        .cfg_pulse_max (cfg_pulse_max),
        .trig_hit      (trig_hit),
        .trig_index    (trig_index),
        .stage_o       (stage_o),
        .seq_reset     (seq_reset),
        .stage_reset   (stage_reset)
    );

    task tick;
        begin
            @(posedge clk);
            #0.1;
        end
    endtask

    task drive;
        input [7:0] s;
        begin
            sample_i     <= s;
            sample_valid <= 1'b1;
            tick;
            sample_valid <= 1'b0;
        end
    endtask

    task wait_hit;
        output integer got;
        integer t;
        begin
            got = 0;
            for (t = 0; t < 40; t = t + 1) begin
                tick;
                if (trig_hit) begin
                    got = 1;
                    t = 40;
                end
            end
        end
    endtask

    task arm_fresh;
        begin
            arm <= 1'b0;
            rst <= 1'b1;
            tick; tick;
            rst <= 1'b0;
            arm <= 1'b1;
            tick;
        end
    endtask

    initial begin
        tick; tick;
        rst <= 1'b0;
        tick;

        // Immediate trigger.
        cfg_immediate  <= 1'b1;
        cfg_n_stages   <= 3'd0;
        arm_fresh;
        drive(8'h00);
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL immediate trigger");
            errors = errors + 1;
        end

        // Single-stage level: D0 high.
        cfg_immediate <= 1'b0;
        cfg_n_stages  <= 3'd1;
        cfg_level_val  <= 16'h0001;
        cfg_level_care <= 16'h0001;
        cfg_edge_kind  <= 32'd0;
        cfg_pulse_min  <= 16'd0;
        cfg_pulse_max  <= 16'd0;
        arm_fresh;
        drive(8'h00);
        drive(8'h00);
        drive(8'h01);
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL level high D0");
            errors = errors + 1;
        end

        // Rising edge on D1.
        cfg_level_care <= 16'h0000;
        cfg_edge_kind  <= 32'h0000_0004; // ch1 rising = 2'b01 at bits [3:2]
        arm_fresh;
        drive(8'h00);
        drive(8'h00);
        drive(8'h02);
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL rising D1");
            errors = errors + 1;
        end

        // Falling edge on D1.
        cfg_edge_kind <= 32'h0000_0008; // ch1 falling = 2'b10
        arm_fresh;
        drive(8'h02);
        drive(8'h02);
        drive(8'h00);
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL falling D1");
            errors = errors + 1;
        end

        // Both edges on D0.
        cfg_edge_kind <= 32'h0000_0003; // ch0 both
        arm_fresh;
        drive(8'h00);
        drive(8'h01);
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL both-edge D0");
            errors = errors + 1;
        end

        // Pulse width: D0 high for 3..5 clocks, then release.
        cfg_edge_kind  <= 32'd0;
        cfg_level_val  <= 16'h0001;
        cfg_level_care <= 16'h0001;
        cfg_pulse_min  <= 16'd3;
        cfg_pulse_max  <= 16'd5;
        arm_fresh;
        drive(8'h00);
        drive(8'h01);
        drive(8'h01);
        drive(8'h01);
        drive(8'h00); // duration 3, in range
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL pulse width 3..5");
            errors = errors + 1;
        end

        // Too-short pulse resets the stage, does not fire.
        arm_fresh;
        drive(8'h01);
        drive(8'h00);
        hits = 0;
        for (i = 0; i < 12; i = i + 1) begin
            tick;
            if (trig_hit) hits = 1;
        end
        if (hits) begin
            $display("FAIL short pulse should not fire");
            errors = errors + 1;
        end

        // Pulse longer than max resets the sequence.
        arm_fresh;
        drive(8'h01);
        drive(8'h01);
        drive(8'h01);
        drive(8'h01);
        drive(8'h01);
        drive(8'h01);
        hits = 0;
        for (i = 0; i < 12; i = i + 1) begin
            tick;
            if (trig_hit) hits = 1;
        end
        if (hits) begin
            $display("FAIL long pulse should not fire");
            errors = errors + 1;
        end

        // 4-stage sequence: D0 rise, D1 high, D2 fall, D3 high.
        cfg_n_stages   <= 3'd4;
        cfg_pulse_min  <= 64'd0;
        cfg_pulse_max  <= 64'd0;
        cfg_level_val  <= {16'h0008, 16'h0000, 16'h0002, 16'h0000};
        cfg_level_care <= {16'h0008, 16'h0000, 16'h0002, 16'h0000};
        cfg_edge_kind  <= {32'h0, 32'h0000_0020, 32'h0, 32'h0000_0001};
        // stage0: D0 rising (bits [1:0]=01)
        // stage1: D1 high
        // stage2: D2 falling (bits [5:4]=10)
        // stage3: D3 high
        arm_fresh;
        drive(8'h00);
        drive(8'h01); // D0 rise
        drive(8'h03); // D1 high
        drive(8'h07); // D2 high
        drive(8'h03); // D2 fall
        drive(8'h0B); // D3 high
        wait_hit(hits);
        if (!hits) begin
            $display("FAIL 4-stage sequence");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS tb_pvla_seq_trigger");
        else
            $display("FAIL tb_pvla_seq_trigger errors=%0d", errors);
        $finish;
    end
endmodule
