# First-batch Alchitry Pt V2 (PT_ALPHA) top-level constraints.
# Catalog IP no longer ships PACKAGE_PIN maps. This file owns FT601,
# sysclk, reset, and LED pins at top-level scope.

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

set_property PACKAGE_PIN P19 [get_ports {led[0]}]
set_property PACKAGE_PIN P20 [get_ports {led[1]}]
set_property PACKAGE_PIN T21 [get_ports {led[2]}]
set_property PACKAGE_PIN R19 [get_ports {led[3]}]
set_property PACKAGE_PIN V22 [get_ports {led[4]}]
set_property PACKAGE_PIN U21 [get_ports {led[5]}]
set_property PACKAGE_PIN T20 [get_ports {led[6]}]
set_property PACKAGE_PIN W20 [get_ports {led[7]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

# PT_ALPHA Ft+ FT601. DATA[0] = AB13.
set_property PACKAGE_PIN H4 [get_ports FT601_clk]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_clk]
create_clock -period 10.000 -name ft_clk -waveform {0.000 5.000} [get_ports FT601_clk]

set_property PACKAGE_PIN AB22 [get_ports FT601_wakeup_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_wakeup_n]
set_property PACKAGE_PIN AB21 [get_ports FT601_reset_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_reset_n]
set_property PACKAGE_PIN N2 [get_ports FT601_rxf_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_rxf_n]
set_property PACKAGE_PIN P2 [get_ports FT601_txe_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_txe_n]
set_property PACKAGE_PIN AB18 [get_ports FT601_oe_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_oe_n]
set_property PACKAGE_PIN AA18 [get_ports FT601_rd_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_rd_n]
set_property PACKAGE_PIN E3 [get_ports FT601_wr_n]
set_property IOSTANDARD LVCMOS33 [get_ports FT601_wr_n]

set_property PACKAGE_PIN M2 [get_ports {FT601_be[0]}]
set_property PACKAGE_PIN M1 [get_ports {FT601_be[1]}]
set_property PACKAGE_PIN L1 [get_ports {FT601_be[2]}]
set_property PACKAGE_PIN F3 [get_ports {FT601_be[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {FT601_be[*]}]

set_property PACKAGE_PIN AB13 [get_ports {FT601_data[0]}]
set_property PACKAGE_PIN AA13 [get_ports {FT601_data[1]}]
set_property PACKAGE_PIN AA11 [get_ports {FT601_data[2]}]
set_property PACKAGE_PIN AA10 [get_ports {FT601_data[3]}]
set_property PACKAGE_PIN AB12 [get_ports {FT601_data[4]}]
set_property PACKAGE_PIN AB11 [get_ports {FT601_data[5]}]
set_property PACKAGE_PIN Y14  [get_ports {FT601_data[6]}]
set_property PACKAGE_PIN W14  [get_ports {FT601_data[7]}]
set_property PACKAGE_PIN AB15 [get_ports {FT601_data[8]}]
set_property PACKAGE_PIN AA15 [get_ports {FT601_data[9]}]
set_property PACKAGE_PIN W16  [get_ports {FT601_data[10]}]
set_property PACKAGE_PIN W15  [get_ports {FT601_data[11]}]
set_property PACKAGE_PIN AB17 [get_ports {FT601_data[12]}]
set_property PACKAGE_PIN AB16 [get_ports {FT601_data[13]}]
set_property PACKAGE_PIN V19  [get_ports {FT601_data[14]}]
set_property PACKAGE_PIN V18  [get_ports {FT601_data[15]}]
set_property PACKAGE_PIN G4   [get_ports {FT601_data[16]}]
set_property PACKAGE_PIN H3   [get_ports {FT601_data[17]}]
set_property PACKAGE_PIN G3   [get_ports {FT601_data[18]}]
set_property PACKAGE_PIN P5   [get_ports {FT601_data[19]}]
set_property PACKAGE_PIN P4   [get_ports {FT601_data[20]}]
set_property PACKAGE_PIN P6   [get_ports {FT601_data[21]}]
set_property PACKAGE_PIN N5   [get_ports {FT601_data[22]}]
set_property PACKAGE_PIN M6   [get_ports {FT601_data[23]}]
set_property PACKAGE_PIN M5   [get_ports {FT601_data[24]}]
set_property PACKAGE_PIN L5   [get_ports {FT601_data[25]}]
set_property PACKAGE_PIN L4   [get_ports {FT601_data[26]}]
set_property PACKAGE_PIN K6   [get_ports {FT601_data[27]}]
set_property PACKAGE_PIN J6   [get_ports {FT601_data[28]}]
set_property PACKAGE_PIN E2   [get_ports {FT601_data[29]}]
set_property PACKAGE_PIN D2   [get_ports {FT601_data[30]}]
set_property PACKAGE_PIN M3   [get_ports {FT601_data[31]}]
set_property IOSTANDARD LVCMOS33 [get_ports {FT601_data[*]}]

set_property SLEW FAST [get_ports {FT601_data[*] FT601_be[*] FT601_oe_n FT601_rd_n FT601_wr_n}]
set_property DRIVE 8   [get_ports {FT601_data[*] FT601_be[*] FT601_oe_n FT601_rd_n FT601_wr_n FT601_reset_n FT601_wakeup_n}]

set_clock_groups -asynchronous \
    -group [get_clocks -include_generated_clocks clk_100mhz] \
    -group [get_clocks -include_generated_clocks ft_clk]

# FT601 I/O timing at top-level. Same numbers as the catalog timing map:
# DS_FT600Q-FT601Q AC + ~0.4 ns Ft+ connector; 0.900 ns output budget.
set_input_delay  -clock [get_clocks ft_clk] -max 7.400 [get_ports {FT601_data[*] FT601_be[*] FT601_rxf_n FT601_txe_n}]
set_input_delay  -clock [get_clocks ft_clk] -min 0.600 [get_ports {FT601_data[*] FT601_be[*] FT601_rxf_n FT601_txe_n}]
set_output_delay -clock [get_clocks ft_clk] -max 0.900 [get_ports {FT601_oe_n FT601_rd_n FT601_wr_n FT601_data[*] FT601_be[*]}]
set_output_delay -clock [get_clocks ft_clk] -min -0.100 [get_ports {FT601_oe_n FT601_rd_n FT601_wr_n FT601_data[*] FT601_be[*]}]

set_false_path -from [get_ports rst_n]
set_false_path -to [get_ports FT601_reset_n]
set_false_path -to [get_ports FT601_wakeup_n]
