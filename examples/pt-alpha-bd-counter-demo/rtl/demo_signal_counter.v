`timescale 1ns / 1ps
// ----------------------------------------------------------------------------
// demo_signal_counter.v - demo signal source for the PVLA counter demo.
//
// A free-running 16-bit binary counter. Its output sig_out[15:0] is wired
// inside the FPGA to the probe_i[15:0] input of the PVLA catalog IP
// (pvla_0, greg676:user:pvla:1.0), so PulseView sees a known, deterministic
// pattern on channels D0..D15 with no external probe wiring.
//
// Clock: clk is the FT601 100 MHz clock (ft_clk). pvla_0's MMCM generates
// clk100 / clk200 / clk400 from ft_clk, so this counter is synchronous with
// every PVLA sample clock and the captured pattern is glitch-free:
//   16-bit @ 100 MS/s : every sample = previous sample + 1
//   8-bit  @ 200 MS/s : each counter value is held for 2 samples (D0..D7)
//   4-bit  @ 400 MS/s : each counter value is held for 4 samples (D0..D3)
// (The board clk pin W19 is also 100 MHz, but it comes from a separate
// oscillator and is asynchronous to ft_clk, so it is not used here.)
//
// rst_n is the board reset (N15), asynchronous to ft_clk. It is synchronized
// into the ft_clk domain here (same 2-flop release the previous RTL top did)
// so the block-design connection rst_n -> demo_signal_counter_0/rst_n is safe.
//
// Pure Verilog-2001 so Vivado IP Integrator can add it with
//   create_bd_cell -type module -reference demo_signal_counter
//
// TO USE YOUR OWN SIGNALS:
//   Replace this module in the block design (demo_signal_counter_0) with
//   your own logic, and drive the 16-bit net that feeds pvla_0/probe_i.
//   Bit n of that net is channel Dn in PulseView.
// ----------------------------------------------------------------------------
module demo_signal_counter (
    input  wire        clk,     // 100 MHz, synchronous with PVLA sampling (ft_clk)
    input  wire        rst_n,   // active-low board reset, async to clk
    output reg  [15:0] sig_out  // increments by 1 every clk cycle
);

    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rst_sync <= 2'b00;
        else
            rst_sync <= {rst_sync[0], 1'b1};
    end
    wire cnt_rst_n = rst_sync[1];

    always @(posedge clk) begin
        if (!cnt_rst_n)
            sig_out <= 16'd0;
        else
            sig_out <= sig_out + 16'd1;
    end

endmodule
