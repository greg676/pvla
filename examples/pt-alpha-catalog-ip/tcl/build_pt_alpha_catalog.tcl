# Batch-build the PT_ALPHA catalog-IP bitstream on xc7a100tfgg484-2.
# Instantiates greg676:user:pvla:1.0 (not a loose copy of the PHY RTL).
#
# From the repo root on a Vivado 2025.2 machine (gj-007):
#   vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/build_pt_alpha_catalog.tcl
#
# SRAM only. This script does not program the FPGA.

if {![info exists part]} {
    set part "xc7a100tfgg484-2"
}
if {![string match -nocase *xc7a100t* $part]} {
    puts "error: this example is xc7a100tfgg484-2 only (got $part)"
    exit 1
}

set script_dir  [file dirname [file normalize [info script]]]
set example_dir [file dirname $script_dir]
set repo_root   [file normalize [file join $example_dir ../..]]
set ip_repo     [file join $repo_root ip]
set project_dir [file join $example_dir vivado_project_pt_alpha]
set project_name "pvla_pt_alpha"

puts "PVLA PT_ALPHA catalog-IP build"
puts "  part    : $part"
puts "  ip repo : $ip_repo"
puts "  VLNV    : greg676:user:pvla:1.0"
puts "  cfg     : C_BOARD=0 PT_ALPHA  C_NUM_CH=8  C_SAMPLE_MHZ=200"
puts "            C_PRETRIG_BRAM=16  C_TRIG_STAGES=4"

create_project -force $project_name $project_dir -part $part
set_property ip_repo_paths $ip_repo [current_project]
update_ip_catalog -rebuild

create_ip -vlnv greg676:user:pvla:1.0 -module_name pvla_0
set_property -dict [list \
    CONFIG.C_BOARD {0} \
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

add_files -norecurse [file join $example_dir rtl pvla_pt_alpha_top.v]
add_files -fileset constrs_1 [file join $example_dir constraints pt_alpha_board.xdc]
set_property top pvla_pt_alpha_top [current_fileset]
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

    set bit_src [file join $project_dir ${project_name}.runs impl_1 pvla_pt_alpha_top.bit]
    file mkdir [file join $example_dir bitstreams]
    set bit_dst [file join $example_dir bitstreams pvla_pt_alpha_top.bit]
    if {[file exists $bit_src]} {
        file copy -force $bit_src $bit_dst
        puts "bitstream   : $bit_dst"
    } else {
        puts "ERROR: bitstream not found at $bit_src"
        exit 1
    }
    if {$wns eq "" || [catch {expr {$wns < 0.0}} wns_fail] || $wns_fail} {
        puts "TIMING NOT MET (WNS=$wns). Inspect the routed timing summary."
        exit 1
    }
    if {$whs eq "" || [catch {expr {$whs < 0.0}} whs_fail] || $whs_fail} {
        puts "TIMING NOT MET (WHS=$whs). Inspect the routed timing summary."
        exit 1
    }
    puts "TIMING MET (WNS=$wns WHS=$whs)."
}

puts "SRAM helper (does not program unless you run it after review):"
puts "  vivado -mode batch -source examples/pt-alpha-catalog-ip/tcl/program_ram.tcl -tclargs examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit"
puts "  examples/pt-alpha-catalog-ip/scripts/program_sram.sh examples/pt-alpha-catalog-ip/bitstreams/pvla_pt_alpha_top.bit"
