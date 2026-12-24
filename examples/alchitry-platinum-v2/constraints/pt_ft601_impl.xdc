# Implementation-only (IOBUF / IOB cells exist). Not used in synthesis.
# Same packing as examples/alchitry-au-v2/constraints/au_ft601_impl.xdc.

set_false_path -quiet -to [get_pins -quiet -hier -filter {REF_PIN_NAME == T}]
set_false_path -quiet -from [get_cells -quiet -hier -regexp {.*data_oe_r_reg.*}] \
    -to [get_ports {ft_data[*] ft_be[*]}]

set_property -quiet IOB FALSE [get_cells -quiet -hier -regexp {.*rxf_r_reg$}]
set_property -quiet IOB FALSE [get_cells -quiet -hier -regexp {.*txe_r_reg$}]
set_property -quiet IOB FALSE [get_cells -quiet -hier -regexp {.*data_i_r_reg(\[[0-9]+\])?$}]
set_property -quiet IOB FALSE [get_cells -quiet -hier -regexp {.*be_i_r_reg(\[[0-9]+\])?$}]
set_property -quiet IOB TRUE [get_cells -quiet -hier -regexp {.*oe_n_r_reg$}]
set_property -quiet IOB TRUE [get_cells -quiet -hier -regexp {.*rd_n_r_reg$}]
set_property -quiet IOB TRUE [get_cells -quiet -hier -regexp {.*wr_n_r_reg$}]
set_property -quiet IOB TRUE [get_cells -quiet -hier -regexp {.*data_oe_r_reg.*}]
set_property -quiet IOB TRUE [get_cells -quiet -hier -regexp {.*data_o_r_reg(\[[0-9]+\])?$}]
set_property -quiet IOB TRUE [get_cells -quiet -hier -regexp {.*be_o_r_reg(\[[0-9]+\])?$}]
