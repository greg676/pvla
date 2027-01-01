# Batch-build the Alchitry Au V2 catalog-IP bitstream on xc7a35tftg256-1.
# Instantiates greg676:user:pvla:1.0 (runtime 4/8/16-bit switching, 4-stage
# sequential triggers, 64 KiB circular pre-trigger BRAM, ID-2 LED blink).
#
# From the repo root on a Vivado 2025.2 machine (gj-007):
#   vivado -mode batch -source examples/alchitry-au-v2/tcl/build_au_v2_catalog.tcl
#
# SRAM only. This script does not program the FPGA.

if {![info exists part]} {
    set part "xc7a35tftg256-1"
}
if {![string match -nocase *xc7a35t* $part]} {
    puts "error: this example is xc7a35tftg256-1 only (got $part)"
    exit 1
}

set script_dir  [file dirname [file normalize [info script]]]
set example_dir [file dirname $script_dir]
set repo_root   [file normalize [file join $example_dir ../..]]
set ip_repo     [file join $repo_root ip]
set project_dir [file join $example_dir vivado_project_au_v2_catalog]
set project_name "pvla_au_v2"

puts "PVLA Alchitry Au V2 catalog-IP build"
puts "  part    : $part"
puts "  ip repo : $ip_repo"
puts "  VLNV    : greg676:user:pvla:1.0"
puts "  cfg     : C_BOARD=2 AU_V2  C_NUM_CH=8  C_SAMPLE_MHZ=200"
puts "            C_PRETRIG_BRAM=16  C_TRIG_STAGES=4"

create_project -force $project_name $project_dir -part $part
set_property ip_repo_paths $ip_repo [current_project]
update_ip_catalog -rebuild

create_ip -vlnv greg676:user:pvla:1.0 -module_name pvla_0
set_property -dict [list \
    CONFIG.C_BOARD {2} \
    CONFIG.C_NUM_CH {8} \
    CONFIG.C_SAMPLE_MHZ {200} \
    CONFIG.C_PRETRIG_BRAM {16} \
    CONFIG.C_TRIG_STAGES {4} \
    CONFIG.C_PHY {0} \
    CONFIG.C_HAS_AXI {0} \
    CONFIG.C_PAD_MODE {0} \
    CONFIG.C_INPUT_PATH {0} \
    CONFIG.C_INCLUDE_BR_XDC {0} \
] [get_ips pvla_0]
generate_target all [get_ips pvla_0]
export_ip_user_files -of_objects [get_ips pvla_0] -no_script -sync -force -quiet
# Global synthesis. OOC IP runs cannot keep top-level IOBUF tristates
# (Synth 8-5799) and turn the FT601 DATA/BE pads into output-only OBUFs.
set_property generate_synth_checkpoint false [get_files pvla_0.xci]

add_files -norecurse [file join $example_dir rtl pvla_au_v2_top.v]
add_files -fileset constrs_1 [file join $example_dir constraints au_v2_board.xdc]
set_property top pvla_au_v2_top [current_fileset]
update_compile_order -fileset sources_1

set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE ExtraTimingOpt [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]

if {![info exists skip_impl] || !$skip_impl} {
    if {![info exists impl_jobs]} {
        set impl_jobs 8
    }
    launch_runs impl_1 -to_step write_bitstream -jobs $impl_jobs
    wait_on_run impl_1

    set impl_status [get_property STATUS [get_runs impl_1]]
    set wns [get_property STATS.WNS [get_runs impl_1]]
    set whs [get_property STATS.WHS [get_runs impl_1]]
    puts "impl STATUS : $impl_status"
    puts "impl WNS    : $wns ns"
    puts "impl WHS    : $whs ns"

    open_run impl_1
    set iobuf_cells [get_cells -hier -quiet -filter {REF_NAME == IOBUF}]
    set n_iobuf [llength $iobuf_cells]
    puts "IOBUF count : $n_iobuf"
    if {$n_iobuf != 36} {
        puts "ERROR: expected 36 FT601 IOBUF cells (32 ft_data + 4 ft_be), found $n_iobuf"
        puts "ERROR: refusing to copy a bitstream whose FT601 pads are not bidirectional"
        exit 1
    }

    report_utilization -file [file join $project_dir utilization_summary.rpt]
    report_timing_summary -delay_type min_max -max_paths 10 -file [file join $project_dir timing_summary.rpt]
    report_io -file [file join $project_dir io_summary.rpt]

    set bit_src [file join $project_dir ${project_name}.runs impl_1 pvla_au_v2_top.bit]
    file mkdir [file join $example_dir bitstreams]
    set bit_dst [file join $example_dir bitstreams pvla_au_v2_top.bit]
    if {[file exists $bit_src]} {
        file copy -force $bit_src $bit_dst
        puts "bitstream   : $bit_dst"
    } else {
        puts "ERROR: bitstream not found at $bit_src"
        exit 1
    }
    if {$wns eq "" || [catch {expr {$wns < 0.0}} wns_fail] || $wns_fail} {
        puts "TIMING NOT MET (WNS=$wns). Inspect $project_dir/timing_summary.rpt."
        exit 1
    }
    if {$whs eq "" || [catch {expr {$whs < 0.0}} whs_fail] || $whs_fail} {
        puts "TIMING NOT MET (WHS=$whs). Inspect $project_dir/timing_summary.rpt."
        exit 1
    }
    puts "TIMING MET (WNS=$wns WHS=$whs)."
}

puts "SRAM helper (does not program unless you run it after review):"
puts "  openFPGALoader -b alchitry_au --write-sram examples/alchitry-au-v2/bitstreams/pvla_au_v2_top.bit"
