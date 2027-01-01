# Alchitry Au V2 (xc7a35tftg256-1) top-level constraints for PVLA + Ft+.
# Catalog IP does not package PACKAGE_PIN maps; this file owns FT601,
# sysclk, reset, and LED pins at top-level scope.
# Pin map matches ip/pvla/xdc/ftplus_ft601_au_v2.xdc and Alchitry Labs 2.0.64
# (AuV2Pin + ft_plus_v2.acf):
#   FT+ uses Bank A (A3..A42, 28 pins) and Bank B (B3..B24, 16 pins).
#   Bank B B27..B78 (36 pins) remain free for user I/O.

set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.SPI_FALL_EDGE YES [current_design]

set_property PACKAGE_PIN N14 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 10.000 -name clk_100mhz -waveform {0.000 5.000} [get_ports clk]
set_input_jitter [get_clocks clk_100mhz] 0.100

set_property PACKAGE_PIN P6 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]

set_property PACKAGE_PIN K13 [get_ports {led[0]}]
set_property PACKAGE_PIN K12 [get_ports {led[1]}]
set_property PACKAGE_PIN L14 [get_ports {led[2]}]
set_property PACKAGE_PIN L13 [get_ports {led[3]}]
set_property PACKAGE_PIN M15 [get_ports {led[4]}]
set_property PACKAGE_PIN M14 [get_ports {led[5]}]
set_property PACKAGE_PIN M12 [get_ports {led[6]}]
set_property PACKAGE_PIN P14 [get_ports {led[7]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

# Alchitry Au V2 + Ft+ FT601. DATA[0] = T8 (Bank B B3).
set_property PACKAGE_PIN D4 [get_ports ft_clk]
set_property IOSTANDARD LVCMOS33 [get_ports ft_clk]
create_clock -period 10.000 -name ft_clk -waveform {0.000 5.000} [get_ports ft_clk]

set_property PACKAGE_PIN N6 [get_ports ft_wakeup]
set_property IOSTANDARD LVCMOS33 [get_ports ft_wakeup]
set_property PACKAGE_PIN M6 [get_ports ft_reset]
set_property IOSTANDARD LVCMOS33 [get_ports ft_reset]
set_property PACKAGE_PIN L2 [get_ports ft_rxf]
set_property IOSTANDARD LVCMOS33 [get_ports ft_rxf]
set_property PACKAGE_PIN L3 [get_ports ft_txe]
set_property IOSTANDARD LVCMOS33 [get_ports ft_txe]
set_property PACKAGE_PIN P9 [get_ports ft_oe]
set_property IOSTANDARD LVCMOS33 [get_ports ft_oe]
set_property PACKAGE_PIN N9 [get_ports ft_rd]
set_property IOSTANDARD LVCMOS33 [get_ports ft_rd]
set_property PACKAGE_PIN J1 [get_ports ft_wr]
set_property IOSTANDARD LVCMOS33 [get_ports ft_wr]

set_property PACKAGE_PIN H1 [get_ports {ft_be[0]}]
set_property PACKAGE_PIN K3 [get_ports {ft_be[1]}]
set_property PACKAGE_PIN K2 [get_ports {ft_be[2]}]
set_property PACKAGE_PIN K1 [get_ports {ft_be[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {ft_be[*]}]

set_property PACKAGE_PIN T8  [get_ports {ft_data[0]}]
set_property PACKAGE_PIN T7  [get_ports {ft_data[1]}]
set_property PACKAGE_PIN T10 [get_ports {ft_data[2]}]
set_property PACKAGE_PIN T9  [get_ports {ft_data[3]}]
set_property PACKAGE_PIN T5  [get_ports {ft_data[4]}]
set_property PACKAGE_PIN R5  [get_ports {ft_data[5]}]
set_property PACKAGE_PIN T12 [get_ports {ft_data[6]}]
set_property PACKAGE_PIN R12 [get_ports {ft_data[7]}]
set_property PACKAGE_PIN R7  [get_ports {ft_data[8]}]
set_property PACKAGE_PIN R6  [get_ports {ft_data[9]}]
set_property PACKAGE_PIN T13 [get_ports {ft_data[10]}]
set_property PACKAGE_PIN R13 [get_ports {ft_data[11]}]
set_property PACKAGE_PIN R8  [get_ports {ft_data[12]}]
set_property PACKAGE_PIN P8  [get_ports {ft_data[13]}]
set_property PACKAGE_PIN T15 [get_ports {ft_data[14]}]
set_property PACKAGE_PIN T14 [get_ports {ft_data[15]}]
set_property PACKAGE_PIN C4  [get_ports {ft_data[16]}]
set_property PACKAGE_PIN E3  [get_ports {ft_data[17]}]
set_property PACKAGE_PIN D3  [get_ports {ft_data[18]}]
set_property PACKAGE_PIN G2  [get_ports {ft_data[19]}]
set_property PACKAGE_PIN G1  [get_ports {ft_data[20]}]
set_property PACKAGE_PIN J5  [get_ports {ft_data[21]}]
set_property PACKAGE_PIN J4  [get_ports {ft_data[22]}]
set_property PACKAGE_PIN G5  [get_ports {ft_data[23]}]
set_property PACKAGE_PIN G4  [get_ports {ft_data[24]}]
set_property PACKAGE_PIN H5  [get_ports {ft_data[25]}]
set_property PACKAGE_PIN H4  [get_ports {ft_data[26]}]
set_property PACKAGE_PIN F2  [get_ports {ft_data[27]}]
set_property PACKAGE_PIN E1  [get_ports {ft_data[28]}]
set_property PACKAGE_PIN J3  [get_ports {ft_data[29]}]
set_property PACKAGE_PIN H3  [get_ports {ft_data[30]}]
set_property PACKAGE_PIN H2  [get_ports {ft_data[31]}]
set_property IOSTANDARD LVCMOS33 [get_ports {ft_data[*]}]

set_property SLEW FAST [get_ports {ft_data[*] ft_be[*] ft_oe ft_rd ft_wr}]
set_property DRIVE 8   [get_ports {ft_data[*] ft_be[*] ft_oe ft_rd ft_wr ft_reset ft_wakeup}]

set_clock_groups -asynchronous \
    -group [get_clocks -include_generated_clocks clk_100mhz] \
    -group [get_clocks -include_generated_clocks ft_clk]

# FT601 I/O timing at top-level. Same numbers as the catalog timing map:
# DS_FT600Q-FT601Q AC + ~0.4 ns Ft+ connector; 0.900 ns output budget.
set_input_delay  -clock [get_clocks ft_clk] -max 7.400 [get_ports {ft_data[*] ft_be[*] ft_rxf ft_txe}]
set_input_delay  -clock [get_clocks ft_clk] -min 0.600 [get_ports {ft_data[*] ft_be[*] ft_rxf ft_txe}]
set_output_delay -clock [get_clocks ft_clk] -max 0.900 [get_ports {ft_oe ft_rd ft_wr ft_data[*] ft_be[*]}]
set_output_delay -clock [get_clocks ft_clk] -min -0.100 [get_ports {ft_oe ft_rd ft_wr ft_data[*] ft_be[*]}]

set_false_path -from [get_ports rst_n]
set_false_path -to [get_ports ft_reset]
set_false_path -to [get_ports ft_wakeup]

# Quasi-static trigger config registers are written over FT601 (100 MHz ft_clk)
# before ARM and held constant throughout capture in the 200 MHz samp_clk domain.
set_max_delay -quiet -datapath_only 8.000 \
    -from [get_cells -hier -quiet -regexp {.*(lvl_val_r|lvl_care_r|edge_r|pw_min_r|pw_max_r)_reg.*}] \
    -to   [get_cells -hier -quiet -regexp {.*u_trig/.*}]
