# Alchitry Platinum V2 board oscillator + reset.
# SCOPED_TO_REF pvla. Only packaged when C_BOARD is PT_ALPHA or PT_V2.
# clk = W19 (100 MHz). rst_n = N15 (active low). LVCMOS33.

set_property PACKAGE_PIN W19 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 10.000 -name clk -waveform {0.000 5.000} [get_ports clk]

set_property PACKAGE_PIN N15 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]
