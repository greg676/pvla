# Build the durable PVLA counter demo as a Vivado 2025.2 IP Integrator
# block design (xc7a100tfgg484-2).
# Uses the repository's ../../ip catalog via relative path.
#
# From repository root:
#   vivado -mode batch -source examples/pt-alpha-bd-counter-demo/tcl/build_demo.tcl
#
# Creates:
#   vivado_project/pvla_counter_demo.xpr
#   vivado_project/pvla_counter_demo.srcs/sources_1/bd/pvla_bd/pvla_bd.bd
#   bitstreams/pvla_counter_demo.bit
# Does not program the FPGA.
#
# Block design pvla_bd:
#   demo_signal_counter_0/sig_out -> pvla_0/probe_i
#   pvla_0/mmcm_locked_o          -> pvla_led_id2_0/mmcm_locked
#   pvla_0/status_o               -> pvla_led_id2_0/status
#   pvla_led_id2_0/led            -> led[7:0]
#   pvla_0/FT601 -> external /FT601 bus interface (all 10 ft_* signals)
#   clk (100 MHz board clock) clocks pvla_0, demo_signal_counter_0, and pvla_led_id2_0

if {![info exists part]} {
    set part "xc7a100tfgg484-2"
}

set script_dir  [file dirname [file normalize [info script]]]
set demo_dir    [file dirname $script_dir]
set ip_repo     [file normalize [file join $demo_dir .. .. ip]]
set project_dir [file join $demo_dir vivado_project]
set project_name "pvla_counter_demo"
set bd_name     "pvla_bd"
set top_name    "pvla_bd_wrapper"

puts "PVLA counter demo BD build"
puts "  demo dir : $demo_dir"
puts "  ip repo  : $ip_repo"
puts "  VLNV     : greg676:user:pvla:1.0"
puts "  cfg      : C_BOARD=0 PT_ALPHA  C_NUM_CH=16  C_INPUT_PATH=1 (probe_i)"
puts "             C_PRETRIG_BRAM=16  C_TRIG_STAGES=4"

create_project -force $project_name $project_dir -part $part
set_property ip_repo_paths $ip_repo [current_project]
update_ip_catalog -rebuild

add_files -norecurse [list \
    [file join $demo_dir rtl demo_signal_counter.v] \
    [file join $demo_dir rtl pvla_led_id2.v]]
update_compile_order -fileset sources_1

create_bd_design $bd_name

# Add the catalog IP first so its block-design hook can promote the single
# FT601 bus interface to the top-level /FT601 interface port.
create_bd_cell -type ip -vlnv greg676:user:pvla:1.0 pvla_0
set_property -dict [list \
    CONFIG.C_BOARD {0} \
    CONFIG.C_NUM_CH {16} \
    CONFIG.C_SAMPLE_MHZ {200} \
    CONFIG.C_PRETRIG_BRAM {16} \
    CONFIG.C_TRIG_STAGES {4} \
    CONFIG.C_PHY {0} \
    CONFIG.C_HAS_AXI {0} \
    CONFIG.C_PAD_MODE {0} \
    CONFIG.C_INPUT_PATH {1} \
    CONFIG.C_INCLUDE_BR_XDC {0} \
] [get_bd_cells pvla_0]

puts "---- pvla_0 BD pins ----"
foreach p [lsort [get_bd_pins -of_objects [get_bd_cells pvla_0]]] {
    set dir ""
    set left ""
    set right ""
    catch { set dir [get_property DIR $p] }
    catch { set left [get_property LEFT $p] }
    catch { set right [get_property RIGHT $p] }
    puts [format "  %-6s %s  left=%s right=%s" $dir $p $left $right]
}
puts "---- BD ports after pvla_0 ----"
foreach p [lsort [get_bd_ports]] {
    set dir ""
    catch { set dir [get_property DIR $p] }
    puts [format "  %-6s %s" $dir $p]
}

create_bd_cell -type module -reference demo_signal_counter demo_signal_counter_0
create_bd_cell -type module -reference pvla_led_id2 pvla_led_id2_0

proc ensure_bd_port {name dir {from ""} {to ""}} {
    set port [get_bd_ports -quiet /$name]
    if {$port eq ""} {
        if {$from eq ""} {
            set port [create_bd_port -dir $dir $name]
        } else {
            set port [create_bd_port -dir $dir -from $from -to $to $name]
        }
        puts "created BD port /$name dir=$dir"
    } else {
        puts "reusing BD port /$name dir=[get_property DIR $port]"
    }
    return $port
}

proc connect_if_needed {args} {
    set objs {}
    foreach a $args {
        if {$a ne ""} {
            lappend objs $a
        }
    }
    if {[llength $objs] < 2} {
        error "connect_if_needed needs at least two objects: $args"
    }
    set net ""
    foreach o $objs {
        set n [get_bd_nets -quiet -of_objects $o]
        if {$n ne ""} {
            set net $n
            break
        }
    }
    if {$net eq ""} {
        connect_bd_net {*}$objs
        return
    }
    foreach o $objs {
        set n [get_bd_nets -quiet -of_objects $o]
        if {$n eq ""} {
            connect_bd_net -net $net $o
        } elseif {$n ne $net} {
            error "objects already on different nets: $o is on $n, expected $net"
        }
    }
}

ensure_bd_port clk I
ensure_bd_port rst_n I
ensure_bd_port led O 7 0

# Connect pvla_0/FT601 as a single external interface port /FT601
set ft_intf [get_bd_intf_pins -quiet pvla_0/FT601]
if {$ft_intf eq ""} {
    error "pvla_0/FT601 bus interface pin not found"
}
if {[get_bd_intf_nets -quiet -of_objects $ft_intf] eq ""} {
    set ext_ft [get_bd_intf_ports -quiet /FT601]
    if {$ext_ft eq ""} {
        make_bd_intf_pins_external -name FT601 $ft_intf
    } else {
        connect_bd_intf_net $ft_intf $ext_ft
    }
}

connect_if_needed [get_bd_ports clk] [get_bd_pins pvla_0/clk] \
    [get_bd_pins demo_signal_counter_0/clk] [get_bd_pins pvla_led_id2_0/clk]

connect_if_needed [get_bd_ports rst_n] [get_bd_pins pvla_0/rst_n] \
    [get_bd_pins demo_signal_counter_0/rst_n] [get_bd_pins pvla_led_id2_0/rst_n]

connect_if_needed [get_bd_pins demo_signal_counter_0/sig_out] [get_bd_pins pvla_0/probe_i]

# IP pin names are status_o and mmcm_locked_o.
connect_if_needed [get_bd_pins pvla_0/mmcm_locked_o] [get_bd_pins pvla_led_id2_0/mmcm_locked]
connect_if_needed [get_bd_pins pvla_0/status_o] [get_bd_pins pvla_led_id2_0/status]
connect_if_needed [get_bd_pins pvla_led_id2_0/led] [get_bd_ports led]

catch { set_property CONFIG.FREQ_HZ 100000000 [get_bd_ports clk] }
catch { set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports rst_n] }

regenerate_bd_layout
set validate_rc [catch { validate_bd_design } validate_msg]
puts "validate_bd_design rc=$validate_rc"
puts $validate_msg
save_bd_design

puts "---- BD cells ----"
foreach c [lsort [get_bd_cells]] {
    puts "  $c  vlnv=[get_property VLNV $c]"
}
puts "---- BD ports ----"
foreach p [lsort [get_bd_ports]] {
    puts "  [get_property DIR $p] $p"
}
puts "---- BD nets ----"
foreach n [lsort [get_bd_nets]] {
    set pins [get_bd_pins -quiet -of_objects $n]
    set ports [get_bd_ports -quiet -of_objects $n]
    puts "  $n : $ports $pins"
}

if {$validate_rc} {
    puts "ERROR: validate_bd_design failed"
    exit 1
}

# Global synthesis. OOC BD/IP runs cannot keep top-level IOBUF tristates
# and turn the FT601 DATA/BE pads into output-only OBUFs.
set_property synth_checkpoint_mode None [get_files ${bd_name}.bd]
generate_target all [get_files ${bd_name}.bd]

set wrapper [make_wrapper -files [get_files ${bd_name}.bd] -top]
puts "wrapper: $wrapper"
add_files -norecurse $wrapper
set_property top $top_name [current_fileset]
update_compile_order -fileset sources_1

add_files -fileset constrs_1 [file join $demo_dir constraints pt_alpha_board.xdc]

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
        exit 1
    }

    set bit_src [file join $project_dir ${project_name}.runs impl_1 ${top_name}.bit]
    file mkdir [file join $demo_dir bitstreams]
    set bit_dst [file join $demo_dir bitstreams pvla_counter_demo.bit]
    if {[file exists $bit_src]} {
        file copy -force $bit_src $bit_dst
        puts "bitstream   : $bit_dst"
    } else {
        puts "ERROR: bitstream not found at $bit_src"
        exit 1
    }
    if {$wns eq "" || [catch {expr {$wns < 0.0}} wns_fail] || $wns_fail} {
        puts "TIMING NOT MET (WNS=$wns)."
        exit 1
    }
    if {$whs eq "" || [catch {expr {$whs < 0.0}} whs_fail] || $whs_fail} {
        puts "TIMING NOT MET (WHS=$whs)."
        exit 1
    }
    puts "TIMING MET (WNS=$wns WHS=$whs)."
}
