`timescale 1ns / 1ps
// ----------------------------------------------------------------------------
// pvla_led_id2.v - shared Pt V2 LED ID block for the PVLA counter demo BD.
//
// Pure Verilog-2001 so Vivado IP Integrator can add it with
//   create_bd_cell -type module -reference pvla_led_id2
//
// Shared Pt V2 LED standard:
//   led[0] P19  ID 2 blink pattern (2 quick blinks, 0.5 s off)
//   led[1] P20  MMCM lock
//   led[2] T21  armed     (status[0])
//   led[3] R19  triggered (status[1])
//   led[7:4]    4-bit build version, LSB on led[4]. Version 1 = 4'b0001.
//
// clk is the board 100 MHz oscillator (W19), the same clock the previous
// RTL top used for the heartbeat.
// ----------------------------------------------------------------------------
module pvla_led_id2 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       mmcm_locked,
    input  wire [7:0] status,
    output wire [7:0] led
);

    localparam [3:0] PVLA_BUILD_VERSION = 4'b0001;

    // Numbered LED ID: HB_BLINKS quick blinks (100 ms on, 100 ms off each,
    // ending on the last on-pulse) followed by a 500 ms off pause, repeating.
    // PVLA = ID 2: slots 0..7 = ON OFF ON OFF OFF OFF OFF OFF (800 ms period).
    localparam integer HB_TICK_CYCLES = 10000000; // 100 ms tick at 100 MHz
    localparam integer HB_BLINKS      = 2;        // PVLA = ID 2
    localparam integer HB_PAUSE_TICKS = 5;        // 500 ms off pause
    localparam integer HB_SLOTS       = (2 * HB_BLINKS - 1) + HB_PAUSE_TICKS;

    reg [23:0] hb_cnt;
    reg [3:0]  hb_slot;
    reg        hb_led;
    wire [3:0] hb_next_slot = (hb_slot == HB_SLOTS[3:0] - 4'd1) ? 4'd0 : hb_slot + 4'd1;

    always @(posedge clk) begin
        if (!rst_n) begin
            hb_cnt  <= 24'd0;
            hb_slot <= 4'd0;
            hb_led  <= 1'b1;
        end else if (hb_cnt == HB_TICK_CYCLES[23:0] - 24'd1) begin
            hb_cnt  <= 24'd0;
            hb_slot <= hb_next_slot;
            hb_led  <= (hb_next_slot < (2 * HB_BLINKS)) && !hb_next_slot[0];
        end else
            hb_cnt <= hb_cnt + 24'd1;
    end

    assign led[0]   = hb_led;
    assign led[1]   = mmcm_locked;
    assign led[2]   = status[0];
    assign led[3]   = status[1];
    assign led[7:4] = PVLA_BUILD_VERSION;

endmodule
