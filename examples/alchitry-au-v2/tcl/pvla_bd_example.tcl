# ── pvla_bd_example.tcl (Au V2) ─────────────────────────────────
# Example Block Design: one PVLA on the proven Au+Ft+ PHY
# (PR #18 Lucid WR, PR #19 4 KiB bursts). No FT601 nets on the canvas.
# SRAM only (do not --write-flash).
#
# Wires /sys_clock + /reset (board_part) or /clk + /rst_n (part only),
# and s_axi_aclk when C_HAS_AXI=1, so validate_bd_design succeeds on
# xc7a35tftg256-1. bd/bd.tcl does that wiring; it does not call
# apply_bd_automation (that re-enters post_config_ip).
#
# From examples/alchitry-au-v2:
#   vivado -mode batch -source tcl/pvla_bd_example.tcl
#
# Optional before sourcing:
#   set pvla_num_ch    8          ;# 4, 8, or 16
#   set pvla_phy       0
#   set pvla_has_axi   0
#   set skip_wrapper   0

if {![info exists pvla_num_ch]}  { set pvla_num_ch  8 }
if {![info exists pvla_phy]}     { set pvla_phy     0 }
if {![info exists pvla_has_axi]} { set pvla_has_axi 0 }
set pvla_board 2

if {$pvla_num_ch != 4 && $pvla_num_ch != 8 && $pvla_num_ch != 16} {
  error "pvla_num_ch must be 4, 8, or 16 (got $pvla_num_ch)"
}

set script_dir  [file dirname [file normalize [info script]]]
set plat_dir    [file dirname $script_dir]
set repo_root   [file dirname [file dirname $plat_dir]]
set ip_repo     [file join $repo_root ip]
set board_repo  [file join $repo_root ip/boards]
set project_dir [file join $plat_dir vivado_project_pvla_bd]
set part        xc7a35tftg256-1

puts "PVLA example BD (Au V2)"
puts "  channels : $pvla_num_ch"
puts "  PHY      : $pvla_phy   (0=FT601 Lucid WR / 4 KiB  1=STREAM)"
puts "  board    : AU_V2"
puts "  AXI-lite : $pvla_has_axi"
puts "  ip repo  : $ip_repo"

if {[file isdirectory $board_repo]} {
  set_param board.repoPaths [list $board_repo]
}

create_project -force pvla_bd $project_dir -part $part
set_property ip_repo_paths $ip_repo [current_project]
update_ip_catalog -rebuild
if {[catch { set_property board_part greg676:alchitry_au_v2:part0:1.0 [current_project] } err]} {
  puts "Board part not applied ($err); using part $part. bd.tcl still wires clk/rst_n."
} else {
  puts "Board part greg676:alchitry_au_v2:part0:1.0"
}

create_bd_design pvla_bd

create_bd_cell -type ip -vlnv greg676:user:pvla:1.0 pvla_0
set_property -dict [list \
  CONFIG.C_NUM_CH          $pvla_num_ch \
  CONFIG.C_SAMPLE_MHZ      {200} \
  CONFIG.C_SAMPLE_DIV      {1} \
  CONFIG.C_SAMPLE_CLK_SRC  {0} \
  CONFIG.C_INPUT_PATH      {0} \
  CONFIG.C_PAD_MODE        {0} \
  CONFIG.C_PRETRIG_BRAM    {16} \
  CONFIG.C_PRETRIG_SAMPLES {65536} \
  CONFIG.C_PHY             $pvla_phy \
  CONFIG.C_BOARD           $pvla_board \
  CONFIG.C_HAS_AXI         $pvla_has_axi \
  CONFIG.C_INCLUDE_BR_XDC  {0} \
  CONFIG.C_DEFAULT_SOURCE  {0} \
] [get_bd_cells pvla_0]

make_bd_pins_external -name probe_i [get_bd_pins pvla_0/probe_i]
make_bd_pins_external -name status_o [get_bd_pins pvla_0/status_o]

set bd_tcl [file join $ip_repo pvla/bd/bd.tcl]
if {![file exists $bd_tcl]} {
  error "missing $bd_tcl"
}
source $bd_tcl
pvla_bd_autoconnect /pvla_0

if {$pvla_has_axi} {
  puts "AXI-lite slave exported. No AXI master invented."
}

regenerate_bd_layout
validate_bd_design -force
save_bd_design

if {![info exists skip_wrapper] || !$skip_wrapper} {
  make_wrapper -files [get_files pvla_bd.bd] -top
  set wrap [get_files -quiet *pvla_bd_wrapper.v]
  if {$wrap eq ""} {
    set wrap [get_files -quiet *pvla_bd_wrapper.vhd]
  }
  if {$wrap ne ""} {
    set_property top [file rootname [file tail $wrap]] [current_fileset]
  }
}

puts "Project: $project_dir/pvla_bd.xpr"
puts "RAM only: openFPGALoader --fpga-part xc7a35tftg256 --write-sram <bit>"
puts "Wrapper target: pvla_bd_wrapper"
