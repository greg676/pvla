# Recreates the first-batch Pt V2 LA capture bitstream
# (xc7a100tfgg484-2 + Ft+ PT_ALPHA, DATA[0] = AB13).
# Sources the consolidated catalog IP hard-trigger RTL in ip/pvla/hdl/.
# BRAM + FT601 only. SRAM only (do not --write-flash).
#
# From examples/alchitry-platinum-v2:
#   vivado -mode batch -source tcl/rebuild_la_capture.tcl
#
# Optional:
#   set skip_impl  1
#   set part "xc7a100tfgg484-2"

if {![info exists ft601_pinout]} {
    set ft601_pinout "pt_alpha"
}
if {$ft601_pinout ne "pt_alpha"} {
    puts "error: this example is first-batch PT_ALPHA only (got $ft601_pinout)"
    exit 1
}
if {![info exists ft601_mode]} {
    set ft601_mode "CAPTURE"
}

set script_dir [file dirname [file normalize [info script]]]
set example_dir [file dirname $script_dir]
set repo_root [file normalize [file join $example_dir ../..]]
set ip_hdl [file join $repo_root ip pvla hdl]

set project_name "la_capture_pt"
set project_dir  [file join $example_dir vivado_project_la_capture]
if {![info exists part]} {
    set part "xc7a100tfgg484-2"
}

puts "FT601 first-batch Pt V2 LA capture project"
puts "  pinout : $ft601_pinout (PT_ALPHA, DATA[0]=AB13)"
puts "  mode   : $ft601_mode"
puts "  part   : $part"
puts "  rtl    : $ip_hdl (catalog IP hard-trigger capture)"
puts "  rate   : 8 ch / 200 MS/s / 50 Mword/s USB"

create_project -force $project_name $project_dir -part $part

add_files -fileset sources_1 [list \
    [file join $ip_hdl ft601_sync_fifo.v] \
    [file join $ip_hdl ft601_reset.v] \
    [file join $ip_hdl la_fifo36_fwft.v] \
    [file join $ip_hdl la_pattern_cmp.v] \
    [file join $ip_hdl pvla_word_packer.v] \
    [file join $ip_hdl pvla_clk_wiz.v] \
    [file join $ip_hdl pvla_internal_src.v] \
    [file join $ip_hdl pvla_capture.v] \
    [file join $example_dir rtl la_capture_top.v] \
]

add_files -fileset constrs_1 [list \
    [file join $example_dir constraints pt_ft601_pins_pt_alpha.xdc] \
    [file join $example_dir constraints pt_ft601_loopback.xdc] \
    [file join $example_dir constraints pt_ft601_impl.xdc] \
]
set_property used_in_synthesis false [get_files -quiet *pt_ft601_impl.xdc]

set_property top la_capture_top [current_fileset]
set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE ExtraTimingOpt [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]

puts "Project created at $project_dir"
puts "RAM program (not flash): openFPGALoader --fpga-part xc7a100tfgg484 --write-sram <bit>"

if {![info exists skip_impl] || !$skip_impl} {
    source [file join $script_dir run_impl.tcl]
}
