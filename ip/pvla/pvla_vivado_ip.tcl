# -- ================================================================================ --
# -- PVLA - Vivado IP Packaging & Customization GUI Setup                             --
# -- -------------------------------------------------------------------------------- --
# -- Vivado catalog packaging: ipx::package_project, xgui pages, HDL generics.        --
# --                                                                                  --
# -- PHY RTL is the Lucid WR / 4 KiB burst core in ip/pvla/hdl/.                      --
# -- Visible 4/8/16 packer. Fabric 8-bit pattern lock.                                --
# --                                                                                  --
# -- In Vivado TCL console, from the repo root or this file's directory:              --
# --   source ip/pvla/pvla_vivado_ip.tcl                                              --
# -- Then: Settings → IP → Repository → <repo>/ip                                     --
# -- -- ================================================================================ --

set script_path [file normalize [info script]]
set ip_dir      [file dirname $script_path]
set repo_root   [file normalize [file join $ip_dir ../..]]
set outputdir   [file join $ip_dir work]
set ip_top      pvla

file mkdir $outputdir
set files [glob -nocomplain "$outputdir/*"]
if {[llength $files] != 0} {
  file delete -force {*}[glob -directory $outputdir *]
}

create_project "pvla-ip" $outputdir -part xc7a100tfgg484-2 -force
set_property INCREMENTAL false [get_filesets sim_1]

set file_list [list \
  [file join $ip_dir hdl/ft601_sync_fifo.v] \
  [file join $ip_dir hdl/ft601_reset.v] \
  [file join $ip_dir hdl/la_fifo36_fwft.v] \
  [file join $ip_dir hdl/la_pattern_cmp.v] \
  [file join $ip_dir hdl/pvla_seq_trigger.v] \
  [file join $ip_dir hdl/pvla_pretrig_bram.v] \
  [file join $ip_dir hdl/pvla_word_packer.v] \
  [file join $ip_dir hdl/pvla_clk_wiz.v] \
  [file join $ip_dir hdl/pvla_samp_clk.v] \
  [file join $ip_dir hdl/pvla_internal_src.v] \
  [file join $ip_dir hdl/pvla_axi_lite.v] \
  [file join $ip_dir hdl/pvla_capture.v] \
  [file join $ip_dir hdl/pvla.v] \
]

set xdc_list [list \
  [file join $ip_dir xdc/ftplus_ft601_pt_alpha.xdc] \
  [file join $ip_dir xdc/ftplus_ft601_pt_v2.xdc] \
  [file join $ip_dir xdc/ftplus_ft601_au_v2.xdc] \
  [file join $ip_dir xdc/ftplus_ft601_timing.xdc] \
  [file join $ip_dir xdc/ftplus_ft601_impl.xdc] \
  [file join $ip_dir xdc/br_bank_a_8ch.xdc] \
  [file join $ip_dir xdc/au_v2_sysclk.xdc] \
  [file join $ip_dir xdc/pt_v2_sysclk.xdc] \
]

add_files $file_list
add_files -fileset constrs_1 $xdc_list
set_property used_in_synthesis false [get_files -quiet *ftplus_ft601_impl.xdc]
set_property top $ip_top [current_fileset]
update_compile_order -fileset sources_1

# Package in-place so <repo>/ip is a valid catalog path.
ipx::package_project -root_dir $ip_dir -vendor greg676 -library user \
  -taxonomy /UserIP -import_files false -set_current true -force

set_property vendor greg676 [ipx::current_core]
set_property library user [ipx::current_core]
set_property name pvla [ipx::current_core]
set_property version 1.0 [ipx::current_core]
set_property display_name "PVLA" [ipx::current_core]
set_property vendor_display_name "greg676" [ipx::current_core]
set_property company_url https://github.com/greg676/pvla [ipx::current_core]
set_property description "PulseView logic analyzer (4/8/16 ch packer). Au V2 first. FT601 Lucid WR / 4 KiB bursts; IOBUF 245 pads; pins in an IP-scoped Ft+ XDC. No DDR3." [ipx::current_core]
set_property supported_families {artix7 Production artix7 Production} [ipx::current_core]

# ── Infer AXI / AXIS / clocks ───────────────────────────────────
ipx::infer_bus_interface s_axi_aclk xilinx.com:signal:clock_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interface clk xilinx.com:signal:clock_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interface sample_clk xilinx.com:signal:clock_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interface ft_clk xilinx.com:signal:clock_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interface s_axi_aresetn xilinx.com:signal:reset_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interface rst_n xilinx.com:signal:reset_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interface sample_rst_n xilinx.com:signal:reset_rtl:1.0 [ipx::current_core]
ipx::infer_bus_interfaces [ipx::current_core]

ipx::associate_bus_interfaces -busif s_axi -clock s_axi_aclk [ipx::current_core]
ipx::associate_bus_interfaces -clock s_axi_aclk -reset s_axi_aresetn [ipx::current_core]
catch { ipx::associate_bus_interfaces -busif m_axis -clock sample_clk [ipx::current_core] }
ipx::associate_bus_interfaces -clock clk -reset rst_n [ipx::current_core]

# Frequency only. Do not add BOARD.ASSOCIATED_PARAM — BoardRule 102
# reconnects sys_clock/reset on open_bd_design ([BD 41-149]).
# bd.tcl wires clk/rst once from post_config_ip.
proc pvla_clk_freq { ifname hz } {
  set bif [ipx::get_bus_interfaces $ifname -of_objects [ipx::current_core]]
  if {$bif eq ""} { return }
  set p [ipx::add_bus_parameter FREQ_HZ $bif]
  set_property value $hz $p
  set_property value_resolve_type generated $p
}
pvla_clk_freq clk 100000000
pvla_clk_freq ft_clk 100000000
pvla_clk_freq s_axi_aclk 100000000
pvla_clk_freq sample_clk 100000000

# ── User parameters ─────────────────────────────────────────────
proc pvla_user_param { name default fmt {min ""} {max ""} } {
  ipx::add_user_parameter $name [ipx::current_core]
  set p [ipx::get_user_parameters $name -of_objects [ipx::current_core]]
  set_property value_resolve_type user $p
  set_property value $default $p
  set_property value_format $fmt $p
  if {$min ne ""} {
    set_property value_validation_type range_long $p
    set_property value_validation_range_minimum $min $p
    set_property value_validation_range_maximum $max $p
  }
  # HDL generic of the same name
  set m [ipx::get_hdl_parameters $name -of_objects [ipx::current_core]]
  if {$m ne ""} {
    set_property value $default $m
    set_property value_format $fmt $m
    set_property value_resolve_type generated $m
  }
}

pvla_user_param C_NUM_CH          8    long
pvla_user_param C_SAMPLE_MHZ      200  long
pvla_user_param C_SAMPLE_DIV      1    long
pvla_user_param C_SAMPLE_CLK_SRC  0    long
pvla_user_param C_INPUT_PATH      0    long
pvla_user_param C_PAD_MODE        0    long
pvla_user_param C_PRETRIG_SAMPLES 65536 long
pvla_user_param C_PRETRIG_BRAM    16   long 4 40
pvla_user_param C_TRIG_STAGES     4    long
pvla_user_param C_DEFAULT_POST    2048 long
pvla_user_param C_PHY             0    long
pvla_user_param C_BOARD           2    long
pvla_user_param C_HAS_AXI         0    long
pvla_user_param C_INCLUDE_BR_XDC  0    long
pvla_user_param C_DEFAULT_SOURCE  0    long

set_property value_validation_type pairs [ipx::get_user_parameters C_NUM_CH -of_objects [ipx::current_core]]
set_property value_validation_pairs {{4 ch (8 samples/word)} 4 {8 ch (4 samples/word)} 8 {16 ch (2 samples/word)} 16} [ipx::get_user_parameters C_NUM_CH -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_PHY -of_objects [ipx::current_core]]
set_property value_validation_pairs {{FT601} 0 {STREAM} 1} [ipx::get_user_parameters C_PHY -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_BOARD -of_objects [ipx::current_core]]
set_property value_validation_pairs {{PT_ALPHA} 0 {PT_V2} 1 {AU_V2} 2} [ipx::get_user_parameters C_BOARD -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_HAS_AXI -of_objects [ipx::current_core]]
set_property value_validation_pairs {{Disabled} 0 {Enabled} 1} [ipx::get_user_parameters C_HAS_AXI -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_INCLUDE_BR_XDC -of_objects [ipx::current_core]]
set_property value_validation_pairs {{No (user-wired)} 0 {Yes (Br Bank A)} 1} [ipx::get_user_parameters C_INCLUDE_BR_XDC -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_SAMPLE_MHZ -of_objects [ipx::current_core]]
set_property value_validation_pairs {{100 MS/s (16ch)} 100 {200 MS/s (8ch)} 200 {400 MS/s (4ch)} 400} [ipx::get_user_parameters C_SAMPLE_MHZ -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_SAMPLE_DIV -of_objects [ipx::current_core]]
set_property value_validation_pairs {{1 (50 Mword/s USB)} 1 {2} 2 {4} 4 {8} 8} [ipx::get_user_parameters C_SAMPLE_DIV -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_SAMPLE_CLK_SRC -of_objects [ipx::current_core]]
set_property value_validation_pairs {{Clocking Wizard from ft_clk (400/200/100)} 0 {External sample_clk} 1} [ipx::get_user_parameters C_SAMPLE_CLK_SRC -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_INPUT_PATH -of_objects [ipx::current_core]]
set_property value_validation_pairs {{Internal fabric} 0 {External pins} 1} [ipx::get_user_parameters C_INPUT_PATH -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_PAD_MODE -of_objects [ipx::current_core]]
set_property value_validation_pairs {{IOBUF 245} 0 {ALWAYS_DRIVE} 1} [ipx::get_user_parameters C_PAD_MODE -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_DEFAULT_SOURCE -of_objects [ipx::current_core]]
set_property value_validation_pairs {{Counter} 0 {Walking-one} 1 {BD probe_i} 2} [ipx::get_user_parameters C_DEFAULT_SOURCE -of_objects [ipx::current_core]]

set_property value_validation_type pairs [ipx::get_user_parameters C_TRIG_STAGES -of_objects [ipx::current_core]]
set_property value_validation_pairs {{1 stage} 1 {2 stages} 2 {3 stages} 3 {4 stages} 4} [ipx::get_user_parameters C_TRIG_STAGES -of_objects [ipx::current_core]]

# ── Port enablement (hide FT601 from STREAM; hide AXIS from FT601) ─
set_property enablement_dependency {$C_PHY == 0} [ipx::get_ports ft_* -of_objects [ipx::current_core]]
set_property enablement_dependency {$C_PHY == 1} [ipx::get_ports m_axis_* -of_objects [ipx::current_core]]
set_property enablement_dependency {$C_PHY == 1 || $C_SAMPLE_CLK_SRC == 1} [ipx::get_ports sample_clk -of_objects [ipx::current_core]]
set_property enablement_dependency {$C_PHY == 1 || $C_SAMPLE_CLK_SRC == 1} [ipx::get_ports sample_rst_n -of_objects [ipx::current_core]]
set_property enablement_dependency {$C_PHY == 0} [ipx::get_ports clk -of_objects [ipx::current_core]]
set_property enablement_dependency {$C_PHY == 0} [ipx::get_ports rst_n -of_objects [ipx::current_core]]
set_property enablement_dependency {$C_HAS_AXI != 0} [ipx::get_ports s_axi_* -of_objects [ipx::current_core]]
catch { set_property enablement_dependency {$C_PHY == 1} [ipx::get_bus_interfaces m_axis -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_HAS_AXI != 0} [ipx::get_bus_interfaces s_axi -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_HAS_AXI != 0} [ipx::get_bus_interfaces s_axi_aclk -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_HAS_AXI != 0} [ipx::get_bus_interfaces s_axi_aresetn -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_PHY == 0} [ipx::get_bus_interfaces clk -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_PHY == 0} [ipx::get_bus_interfaces rst_n -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_PHY == 0} [ipx::get_bus_interfaces ft_clk -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_PHY == 1 || $C_SAMPLE_CLK_SRC == 1} [ipx::get_bus_interfaces sample_clk -of_objects [ipx::current_core]] }
catch { set_property enablement_dependency {$C_PHY == 1 || $C_SAMPLE_CLK_SRC == 1} [ipx::get_bus_interfaces sample_rst_n -of_objects [ipx::current_core]] }

# probe_i width follows C_NUM_CH (HDL parameter already drives the port)

# ── Scoped XDCs (MIG-style pin files, attached to this instance) ─
proc pvla_add_xdc { relpath {synth 1} } {
  set core [ipx::current_core]
  set fg [ipx::get_file_groups xilinx_implementation -of_objects $core]
  if {$fg eq ""} {
    ipx::add_file_group -type implementation xilinx_implementation $core
    set fg [ipx::get_file_groups xilinx_implementation -of_objects $core]
  }
  ipx::add_file $relpath $fg
  set f [ipx::get_files $relpath -of_objects $fg]
  set_property type xdc $f
  if {$synth} {
    set_property used_in {synthesis implementation} $f
  } else {
    set_property used_in {implementation} $f
  }
  catch { set_property scoped_to_ref pvla $f }
  catch { set_property SCOPED_TO_REF pvla $f }
  return $f
}

set f_alpha [pvla_add_xdc xdc/ftplus_ft601_pt_alpha.xdc 1]
set f_v2    [pvla_add_xdc xdc/ftplus_ft601_pt_v2.xdc 1]
set f_au    [pvla_add_xdc xdc/ftplus_ft601_au_v2.xdc 1]
set f_time  [pvla_add_xdc xdc/ftplus_ft601_timing.xdc 1]
set f_impl  [pvla_add_xdc xdc/ftplus_ft601_impl.xdc 0]
set f_br    [pvla_add_xdc xdc/br_bank_a_8ch.xdc 1]
set f_auclk [pvla_add_xdc xdc/au_v2_sysclk.xdc 1]
set f_ptclk [pvla_add_xdc xdc/pt_v2_sysclk.xdc 1]

set_property enablement_tcl_expr {$C_PHY == 0 && $C_BOARD == 0} $f_alpha
set_property enablement_tcl_expr {$C_PHY == 0 && $C_BOARD == 1} $f_v2
set_property enablement_tcl_expr {$C_PHY == 0 && $C_BOARD == 2} $f_au
set_property enablement_tcl_expr {$C_PHY == 0} $f_time
set_property enablement_tcl_expr {$C_PHY == 0} $f_impl
set_property enablement_tcl_expr {$C_INCLUDE_BR_XDC != 0} $f_br
set_property enablement_tcl_expr {$C_PHY == 0 && $C_BOARD == 2} $f_auclk
set_property enablement_tcl_expr {$C_PHY == 0 && ($C_BOARD == 0 || $C_BOARD == 1)} $f_ptclk

# ── GUI ─────────────────────────────────────────────────────────
proc setup_ip_gui {} {
  proc set_param_properties {name {display_name ""} {tooltip ""} {enablement_expr ""} {value_expr ""}} {
    set param_spec [ipgui::get_guiparamspec -name $name -component [ipx::current_core]]
    set user_param [ipx::get_user_parameters $name -of_objects [ipx::current_core]]
    if {$display_name ne ""} {
      set_property display_name $display_name $param_spec
    }
    if {$tooltip ne ""} {
      set_property tooltip $tooltip $param_spec
    }
    if {$enablement_expr ne ""} {
      set_property enablement_tcl_expr $enablement_expr $user_param
    }
    if {$value_expr ne ""} {
      set_property value_tcl_expr $value_expr $user_param
    }
  }

  set page [ipgui::get_pagespec -name "Page 0" -component [ipx::current_core]]
  if {$page ne ""} {
    ipgui::remove_page -component [ipx::current_core] $page
  }

  set page [ipgui::add_page -name {General} -component [ipx::current_core] -display_name {General}]
  ipgui::add_static_text -name {About} -component [ipx::current_core] -parent $page \
    -text {PVLA packs 4/8/16 channels into 32-bit FT601 USB words. All three packers exist; mux by width. Clocking Wizard (7 outs, enables): 400/200/100 MHz for 4/8/16 ch = 50 Mword/s USB. Not 800/400/200. Default: Au V2, internal counter, IOBUF 245, host OUT ARM/QUERY. 4 KiB WR-after-TXE. No DDR3.}

  set g [ipgui::add_group -name {Capture} -component [ipx::current_core] -parent $page -display_name {Capture}]
  foreach n {C_NUM_CH C_INPUT_PATH C_DEFAULT_SOURCE C_PRETRIG_BRAM C_PRETRIG_SAMPLES C_TRIG_STAGES C_DEFAULT_POST} {
    ipgui::add_param -name $n -component [ipx::current_core] -parent $g
  }
  set_param_properties C_NUM_CH {Channels (4 / 8 / 16)} {Packing mode. 8 default. 4ch: 8 samples/word, 8ch: 4, 16ch: 2.}
  set_param_properties C_INPUT_PATH {Input path} {Internal fabric OR external LVCMOS33 pins. Not mixed.}
  set_param_properties C_DEFAULT_SOURCE {Internal source} {Counter / walking-one / BD probe_i. Ignored when path is External.} {$C_INPUT_PATH == 0}
  set_param_properties C_PRETRIG_BRAM {Pre-trigger BRAM (RAMB36)} {4-40 RAMB36 circular buffer. Default 16 = 64 KiB. No DDR3.}
  set_param_properties C_PRETRIG_SAMPLES {Pre-trigger samples (derived)} {C_PRETRIG_BRAM * 1024 * (32/C_NUM_CH). Default exceeds 16k samples.}
  set_param_properties C_TRIG_STAGES {Hardware trigger stages} {1-4 sequential fabric stages: levels, edges, pulse widths.}
  set_param_properties C_DEFAULT_POST {Default post-trigger samples} {}

  set g [ipgui::add_group -name {Clocks} -component [ipx::current_core] -parent $page -display_name {Clocks vs FT601 100 MHz}]
  foreach n {C_SAMPLE_CLK_SRC C_SAMPLE_MHZ C_SAMPLE_DIV} {
    ipgui::add_param -name $n -component [ipx::current_core] -parent $g
  }
  ipgui::add_static_text -name {RateMath} -component [ipx::current_core] -parent $g \
    -text {Clocking Wizard from ft_clk (7 outs, enables): clk_out1/2/3 = 100/200/400 MHz for 16/8/4 ch. Wizard C_NUM_CH picks the already-buffered MMCM clock (no BUFGMUX cascade). usb_Mword/s = C_SAMPLE_MHZ / (32/C_NUM_CH) / C_SAMPLE_DIV. Default div=1 -> 50 Mword/s USB.}
  set_param_properties C_SAMPLE_CLK_SRC {Sample clock} {Clocking Wizard from ft_clk (400/200/100 MHz for 4/8/16 ch, 7 outs with enables) or external sample_clk.}
  set_param_properties C_SAMPLE_MHZ {Advertised sample rate} {Safe set: 400/200/100 MS/s for 4/8/16 ch = 50 Mword/s USB. Not 800/400/200.} {} {$C_NUM_CH == 4 ? 400 : ($C_NUM_CH == 16 ? 100 : 200)}
  set_param_properties C_SAMPLE_DIV {Sample divider} {Extra 1/2/4/8 from the advertised rate. Default 1 keeps 50 Mword/s USB.}

  set g [ipgui::add_group -name {PHY} -component [ipx::current_core] -parent $page -display_name {PHY and board}]
  foreach n {C_PHY C_BOARD C_PAD_MODE C_INCLUDE_BR_XDC} {
    ipgui::add_param -name $n -component [ipx::current_core] -parent $g
  }
  set_param_properties C_PHY {PHY} {FT601 pads are auto-pinned. STREAM exposes m_axis_*.}
  set_param_properties C_BOARD {Ft+ board pinout} {Default AU_V2. PT_ALPHA first-batch DATA[0:13]; PT_V2 production Pt.} {$C_PHY == 0}
  set_param_properties C_PAD_MODE {DATA pads} {IOBUF 245 (default, real 32-bit inout). ALWAYS_DRIVE is the proven OBUF TX escape hatch.} {$C_PHY == 0}
  set_param_properties C_INCLUDE_BR_XDC {Include Br Bank A probe XDC} {Optional. Probe ports stay user-wired unless enabled. Pt only.} {$C_INPUT_PATH == 1}

  set g [ipgui::add_group -name {AXI} -component [ipx::current_core] -parent $page -display_name {AXI4-Lite}]
  ipgui::add_param -name C_HAS_AXI -component [ipx::current_core] -parent $g
  set_param_properties C_HAS_AXI {AXI4-Lite slave} {Arm / trigger / status. Same command word as the FT601 host path.}
}

setup_ip_gui

# ── BD Tcl + GUI + upgrade ──────────────────────────────────────
# xilinx_blockdiagram is the group Vivado sources for init/post_propagate.
# Keep a copy in blockdiagramautomation so Connection Automation sees it too.
set bd_hooks [ipx::add_file_group -type {block_diagram} {} [ipx::current_core]]
ipx::add_file bd/bd.tcl $bd_hooks
set_property type tclSource [ipx::get_files bd/bd.tcl -of_objects $bd_hooks]
catch {
  set bd_auto [ipx::add_file_group -type {block_diagram_automation} {} [ipx::current_core]]
  ipx::add_file bd/bd.tcl $bd_auto
}

# Real Clocking Wizard (PG065) when this script runs in Vivado. Zip catalog
# still uses hdl/pvla_clk_wiz.v (same 7 outs / enables, MMCME2_ADV) because
# a nested 2025.2 .xci cannot be hand-authored here.
#   create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 \
#     -module_name clk_wiz_pvla
#   CONFIG.CLKOUT1_USED true  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 100.000
#   CONFIG.CLKOUT2_USED true  CONFIG.CLKOUT2_REQUESTED_OUT_FREQ 200.000
#   CONFIG.CLKOUT3_USED true  CONFIG.CLKOUT3_REQUESTED_OUT_FREQ 400.000
#   CONFIG.CLKOUT4_USED false ... CONFIG.CLKOUT7_USED false
#   CONFIG.PRIM_IN_FREQ 100.000  CONFIG.PRIMITIVE MMCM

set_property previous_version_for_upgrade greg676:user:pvla:1.0 [ipx::current_core]
set_property core_revision 17 [ipx::current_core]

ipx::create_xgui_files [ipx::current_core]
ipx::update_checksums [ipx::current_core]
ipx::save_core [ipx::current_core]

# save_core has dropped per-file XDC enablement / scoped_to_ref in the
# committed catalog XML. Re-stamp so C_BOARD cannot enable every Ft+ pin
# map at once (AU ft_data[26] on H4 vs PT ft_clk on H4).
if {[catch {
  exec python3 [file join $ip_dir scripts/stamp_xdc_enablement.py]
} stamp_err]} {
  puts "WARNING: could not stamp XDC enablement into component.xml: $stamp_err"
}

set_property ip_repo_paths $ip_dir [current_project]
update_ip_catalog

puts "PVLA packaged at $ip_dir"
puts "Add IP repository: $repo_root/ip"
puts "VLNV: greg676:user:pvla:1.0"
puts "PHY: ip/pvla/hdl (Lucid WR, 4 KiB, IOBUF default, fabric pattern lock)"

close_project
