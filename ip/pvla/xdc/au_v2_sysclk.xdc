# Alchitry Au V2 board oscillator + reset button.
# SCOPED_TO_REF pvla. clk is the FT601 reset-sequencer clock, not ft_clk.
# CLOCK = N14 (100 MHz). RESET = P6 (active low). LVCMOS33.

set_property PACKAGE_PIN N14 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 10.000 -name clk -waveform {0.000 5.000} [get_ports clk]

set_property PACKAGE_PIN P6 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]
