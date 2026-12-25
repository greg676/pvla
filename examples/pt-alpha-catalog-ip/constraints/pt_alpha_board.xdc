# First-batch Alchitry Pt V2 board clock / reset / LEDs.
# Ft+ PACKAGE_PIN maps come from the catalog IP XDCs when C_BOARD=PT_ALPHA.
# Do not duplicate FT601 pins here.

set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 66 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.SPI_FALL_EDGE YES [current_design]

set_property PACKAGE_PIN W19 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 10.000 -name clk_100mhz -waveform {0.000 5.000} [get_ports clk]
set_input_jitter [get_clocks clk_100mhz] 0.100

set_property PACKAGE_PIN N15 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]

# Onboard LEDs. led[0] is the ~2 Hz heartbeat on P19.
set_property PACKAGE_PIN P19 [get_ports {led[0]}]
set_property PACKAGE_PIN P20 [get_ports {led[1]}]
set_property PACKAGE_PIN T21 [get_ports {led[2]}]
set_property PACKAGE_PIN R19 [get_ports {led[3]}]
set_property PACKAGE_PIN V22 [get_ports {led[4]}]
set_property PACKAGE_PIN U21 [get_ports {led[5]}]
set_property PACKAGE_PIN T20 [get_ports {led[6]}]
set_property PACKAGE_PIN W20 [get_ports {led[7]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

set_clock_groups -asynchronous \
    -group [get_clocks -include_generated_clocks clk_100mhz] \
    -group [get_clocks -include_generated_clocks ft_clk]

set_false_path -from [get_ports rst_n]
