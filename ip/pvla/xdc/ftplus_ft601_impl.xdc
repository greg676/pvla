# PVLA IP-scoped implementation-only (IOBUF / IOB cells exist).
# used_in_synthesis = false. Same packing as PR #18 au_ft601_impl.xdc:
# input FFs stay in fabric (7-series IOB ZHOLD); output IOB FFs kept.
# T (tristate) is a protocol false path — ALWAYS_DRIVE uses OBUF.
#
# Guard every set_property. Vivado Common 17-55 is critical when
# set_property is handed an empty list (BE regs may be named
# be_i_r_reg[0] or be_i_r_reg_0 after synthesis).

set_false_path -quiet -to [get_pins -quiet -hier -filter {REF_PIN_NAME == T}]
set_false_path -quiet -from [get_cells -quiet -hier -regexp {.*data_oe_r_reg.*}] \
    -to [get_ports {ft_data[*] ft_be[*]}]

foreach {pvla_iob_pat pvla_iob_val} {
    {.*rxf_r_reg$} FALSE
    {.*txe_r_reg$} FALSE
    {.*data_i_r_reg(\[[0-9]+\])?$} FALSE
    {.*data_i_r_reg_[0-9]+$} FALSE
    {.*be_i_r_reg(\[[0-9]+\])?$} FALSE
    {.*be_i_r_reg_[0-9]+$} FALSE
    {.*oe_n_r_reg$} TRUE
    {.*rd_n_r_reg$} TRUE
    {.*wr_n_r_reg$} TRUE
    {.*data_oe_r_reg.*} TRUE
    {.*data_o_r_reg(\[[0-9]+\])?$} TRUE
    {.*data_o_r_reg_[0-9]+$} TRUE
    {.*be_o_r_reg(\[[0-9]+\])?$} TRUE
    {.*be_o_r_reg_[0-9]+$} TRUE
} {
    set pvla_iob_cells [get_cells -quiet -hier -regexp $pvla_iob_pat]
    if {[llength $pvla_iob_cells]} {
        set_property -quiet IOB $pvla_iob_val $pvla_iob_cells
    }
}
