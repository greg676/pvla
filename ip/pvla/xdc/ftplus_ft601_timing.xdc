# PVLA catalog FT601 timing placeholder.
# Board wrappers own ft_clk and the FT601 PACKAGE_PIN map. Do not query
# wrapper ports or clocks from this packaged IP file: those lookups fail
# (Vivado 12-4739 / Constraints 18-512) and the I/O delays never land.
#
# PT_ALPHA values, applied in examples/pt-alpha-catalog-ip/constraints/pt_alpha_board.xdc:
#   set_input_delay  -clock ft_clk -max 7.400 / -min 0.600
#   set_output_delay -clock ft_clk -max 0.900 / -min -0.100
# Output max 0.900 ns is the packed-IOB budget (Lucid DATA-before-WR).
