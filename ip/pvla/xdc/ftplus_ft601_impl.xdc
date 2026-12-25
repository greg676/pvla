# PVLA implementation-only IOB packing. used_in_synthesis = false.
# Input FFs stay in fabric (7-series IOB ZHOLD); output IOB FFs kept.
# T (tristate) is a protocol false path — ALWAYS_DRIVE uses OBUF.
# Keep this file as plain XDC statements only (no Tcl loops).
# -quiet keeps Common 17-55 from firing when a BE cell name is absent.

set_false_path -quiet -to [get_pins -quiet -hier -filter {REF_PIN_NAME == T}]
set_false_path -quiet -from [get_cells -quiet -hier -regexp {.*data_oe_r_reg.*}] \
    -to [get_ports {ft_data[*] ft_be[*]}]

set_property -quiet IOB FALSE [get_cells -hier -quiet -filter {NAME =~ *rxf_r_reg}]
set_property -quiet IOB FALSE [get_cells -hier -quiet -filter {NAME =~ *txe_r_reg}]
set_property -quiet IOB FALSE [get_cells -hier -quiet -filter {NAME =~ *data_i_r_reg*}]
set_property -quiet IOB FALSE [get_cells -hier -quiet -filter {NAME =~ *be_i_r_reg*}]
set_property -quiet IOB TRUE  [get_cells -hier -quiet -filter {NAME =~ *oe_n_r_reg}]
set_property -quiet IOB TRUE  [get_cells -hier -quiet -filter {NAME =~ *rd_n_r_reg}]
set_property -quiet IOB TRUE  [get_cells -hier -quiet -filter {NAME =~ *wr_n_r_reg}]
set_property -quiet IOB TRUE  [get_cells -hier -quiet -filter {NAME =~ *data_oe_r_reg*}]
set_property -quiet IOB TRUE  [get_cells -hier -quiet -filter {NAME =~ *data_o_r_reg*}]
set_property -quiet IOB TRUE  [get_cells -hier -quiet -filter {NAME =~ *be_o_r_reg*}]
