# PVLA Block Design hooks.
# Lives in the xilinx_blockdiagram file group so Vivado calls
# init / post_config_ip / post_propagate when the IP is dropped on a BD.
#
# Do NOT call apply_bd_automation from these hooks. That re-enters
# post_config_ip ([BD 41-1273] nested evaluations) and GUI Connection
# Automation then reports [BD 5-145]. Wire clk/rst and promote ft_*
# ourselves — the Tcl path that already validates.
#
# One clock/reset naming scheme:
#   board_part set  -> /sys_clock + /reset  (same names BoardRule 102 uses)
#   part only       -> /clk + /rst_n
# Never create both pairs. Reuse whichever already exists.
# Do not list pvla in board ip_associated_rules and do not set
# BOARD.ASSOCIATED_PARAM on clk/rst_n — that retriggers BoardRule 102
# on open_bd_design ([BD 41-149] Port reset / sys_clock already connected).
#
# open_bd_design calls post_propagate, not post_config_ip. Wiring
# already lives in the .bd; do not connect again ([BD 41-149]).
# Never make_bd_pins_external (it suffixes _1). No AXI master.

proc init { cellpath otherInfo } {}

proc post_config_ip { cellpath otherInfo } {
  pvla_bd_autoconnect $cellpath
}

proc propagate { cellpath otherInfo } {}

proc post_propagate { cellpath otherInfo } {
  return
}

if {![info exists ::pvla_bd_busy]} {
  set ::pvla_bd_busy 0
}

proc pvla_bd_has_net { obj } {
  if {$obj eq ""} {
    return 0
  }
  set nets ""
  catch { set nets [get_bd_nets -quiet -of_objects $obj] }
  if {$nets ne ""} {
    return 1
  }
  set inets ""
  catch { set inets [get_bd_intf_nets -quiet -of_objects $obj] }
  if {$inets ne ""} {
    return 1
  }
  set netprop ""
  catch { set netprop [get_property NET $obj] }
  if {$netprop ne ""} {
    return 1
  }
  return 0
}

proc pvla_bd_dangling { obj } {
  if {$obj eq ""} {
    return 1
  }
  return [expr {![pvla_bd_has_net $obj]}]
}

proc pvla_bd_find_port { names } {
  foreach n $names {
    set p [get_bd_ports -quiet /$n]
    if {$p ne ""} {
      return $p
    }
  }
  return ""
}

proc pvla_bd_ensure_clk_port { name freq associated_reset } {
  set port [pvla_bd_find_port [list $name sys_clock clk]]
  if {$port eq ""} {
    if {[catch { set port [create_bd_port -dir I -type clk -freq_hz $freq $name] }]} {
      return ""
    }
  }
  catch { set_property CONFIG.FREQ_HZ $freq $port }
  if {$associated_reset ne "" && [pvla_bd_find_port [list $associated_reset reset rst_n]] ne ""} {
    set rst_name $associated_reset
    set rstp [pvla_bd_find_port [list reset rst_n $associated_reset]]
    if {$rstp ne ""} {
      catch { set rst_name [get_property NAME $rstp] }
    }
    catch { set_property CONFIG.ASSOCIATED_RESET $rst_name $port }
  }
  return $port
}

proc pvla_bd_ensure_rst_port { name } {
  set port [pvla_bd_find_port [list $name reset rst_n]]
  if {$port eq ""} {
    if {[catch { set port [create_bd_port -dir I -type rst $name] }]} {
      return ""
    }
  }
  catch { set_property CONFIG.POLARITY ACTIVE_LOW $port }
  return $port
}

proc pvla_bd_connect { pin port } {
  if {$pin eq "" || $port eq ""} {
    return
  }
  if {[pvla_bd_has_net $pin]} {
    return
  }
  catch { connect_bd_net $pin $port }
}

# Promote a pin to /$name. If /$name already exists this is a saved BD
# or a prior hook run — do not connect_bd_net ([BD 41-149] on reopen).
proc pvla_bd_promote_pin { pin name {clk_type 0} } {
  if {$pin eq ""} {
    return
  }
  if {[pvla_bd_has_net $pin]} {
    return
  }
  set port [get_bd_ports -quiet /$name]
  if {$port ne ""} {
    return
  }
  set dir I
  catch { set dir [get_property DIR $pin] }
  set left ""
  catch { set left [get_property LEFT $pin] }
  set rc 1
  if {$clk_type} {
    set rc [catch { set port [create_bd_port -dir I -type clk -freq_hz 100000000 $name] }]
  } elseif {$left eq ""} {
    set rc [catch { set port [create_bd_port -dir $dir $name] }]
  } else {
    set right 0
    catch { set right [get_property RIGHT $pin] }
    set rc [catch { set port [create_bd_port -dir $dir -from $left -to $right $name] }]
  }
  if {$rc || $port eq ""} {
    set port [get_bd_ports -quiet /$name]
  }
  if {$port eq ""} {
    return
  }
  pvla_bd_connect $pin $port
}

proc pvla_bd_clk_rst_names {} {
  set existing_clk [pvla_bd_find_port {sys_clock clk}]
  set existing_rst [pvla_bd_find_port {reset rst_n}]
  if {$existing_clk ne ""} {
    set clk_name ""
    catch { set clk_name [get_property NAME $existing_clk] }
    set rst_name rst_n
    if {$existing_rst ne ""} {
      catch { set rst_name [get_property NAME $existing_rst] }
    } elseif {[current_board_part -quiet] ne ""} {
      set rst_name reset
    }
    return [list $clk_name $rst_name]
  }
  if {[current_board_part -quiet] ne ""} {
    return {sys_clock reset}
  }
  return {clk rst_n}
}

proc pvla_bd_autoconnect { cellpath } {
  if {[info exists ::pvla_bd_busy] && $::pvla_bd_busy} {
    return
  }
  set ::pvla_bd_busy 1
  catch { pvla_bd_autoconnect_i $cellpath }
  set ::pvla_bd_busy 0
}

# Wire one PVLA cell. Safe to call more than once: connected pins are skipped.
proc pvla_bd_autoconnect_i { cellpath } {
  set cell [get_bd_cells -quiet $cellpath]
  if {$cell eq ""} {
    return
  }

  set phy 0
  set has_axi 0
  set clk_src 0
  catch { set phy [get_property CONFIG.C_PHY $cell] }
  catch { set has_axi [get_property CONFIG.C_HAS_AXI $cell] }
  catch { set clk_src [get_property CONFIG.C_SAMPLE_CLK_SRC $cell] }

  if {$phy == 0} {
    set clk_pin [get_bd_pins -quiet $cellpath/clk]
    set rst_pin [get_bd_pins -quiet $cellpath/rst_n]
    set clk_rst [pvla_bd_clk_rst_names]
    set clk_name [lindex $clk_rst 0]
    set rst_name [lindex $clk_rst 1]

    if {![pvla_bd_has_net $clk_pin] && [pvla_bd_find_port [list $clk_name sys_clock clk]] eq ""} {
      pvla_bd_connect $clk_pin [pvla_bd_ensure_clk_port $clk_name 100000000 $rst_name]
    }
    if {![pvla_bd_has_net $rst_pin] && [pvla_bd_find_port [list $rst_name reset rst_n]] eq ""} {
      set rst_port [pvla_bd_ensure_rst_port $rst_name]
      pvla_bd_connect $rst_pin $rst_port
      set clk_port [pvla_bd_find_port [list $clk_name sys_clock clk]]
      if {$clk_port ne "" && $rst_port ne ""} {
        set rn $rst_name
        catch { set rn [get_property NAME $rst_port] }
        catch { set_property CONFIG.ASSOCIATED_RESET $rn $clk_port }
      }
    }

    set ft_intf [get_bd_intf_pins -quiet $cellpath/FT601]
    if {$ft_intf ne ""} {
      if {![pvla_bd_has_net $ft_intf]} {
        # Only promote FT601 when no /FT601 port exists yet. While a saved BD
        # is being read, post_config_ip runs before the saved interface nets
        # are attached, so pvla_bd_has_net reports the pin as unconnected.
        # Re-connecting then raises [BD 41-115] "Interface port FT601 already
        # has a connection" and open_bd_design fails. An existing /FT601 port
        # means the saved design (or the user) owns that connection.
        set ext_ft [get_bd_intf_ports -quiet /FT601]
        if {$ext_ft eq ""} {
          catch { set ext_ft [create_bd_intf_port -mode Master -vlnv greg676:interface:ft601_rtl:1.0 FT601] }
          if {$ext_ft ne ""} {
            catch { connect_bd_intf_net $ft_intf $ext_ft }
          }
        }
      }
    } else {
      # Legacy fallback if FT601 bus interface is absent
      pvla_bd_promote_pin [get_bd_pins -quiet $cellpath/ft_clk] ft_clk 1
      foreach p {ft_wakeup ft_reset ft_rxf ft_txe ft_oe ft_rd ft_wr ft_be ft_data} {
        pvla_bd_promote_pin [get_bd_pins -quiet $cellpath/$p] $p 0
      }
      set ftclk [get_bd_ports -quiet /ft_clk]
      if {$ftclk ne ""} {
        catch { set_property CONFIG.FREQ_HZ 100000000 $ftclk }
      }
    }
  } else {
    set sclk [get_bd_pins -quiet $cellpath/sample_clk]
    set srst [get_bd_pins -quiet $cellpath/sample_rst_n]
    if {![pvla_bd_has_net $sclk]} {
      pvla_bd_connect $sclk [pvla_bd_ensure_clk_port sample_clk 100000000 sample_rst_n]
    }
    if {![pvla_bd_has_net $srst]} {
      pvla_bd_connect $srst [pvla_bd_ensure_rst_port sample_rst_n]
    }
    set axis [get_bd_intf_pins -quiet $cellpath/m_axis]
    if {$axis ne "" && [get_bd_intf_nets -quiet -of_objects $axis] eq ""} {
      catch { make_bd_intf_pins_external -name m_axis $axis }
    }
  }

  set srst [get_bd_pins -quiet $cellpath/sample_rst_n]
  if {$srst ne "" && ![pvla_bd_has_net $srst] && $phy == 0 && $clk_src == 0} {
    set rst_port [pvla_bd_find_port {reset rst_n}]
    if {$rst_port ne ""} {
      pvla_bd_connect $srst $rst_port
    }
  }

  # AXI-lite is optional and off by default. Clock from the same sys clock.
  # Do not create a SmartConnect / AXI interconnect / dummy master.
  set aclk [get_bd_pins -quiet $cellpath/s_axi_aclk]
  set arst [get_bd_pins -quiet $cellpath/s_axi_aresetn]
  if {$aclk ne "" && ![pvla_bd_has_net $aclk]} {
    pvla_bd_connect $aclk [pvla_bd_find_port {sys_clock clk}]
  }
  if {$arst ne "" && ![pvla_bd_has_net $arst]} {
    pvla_bd_connect $arst [pvla_bd_find_port {reset rst_n}]
  }
  if {$has_axi} {
    set saxi [get_bd_intf_pins -quiet $cellpath/s_axi]
    if {$saxi ne "" && [get_bd_intf_nets -quiet -of_objects $saxi] eq ""} {
      catch { make_bd_intf_pins_external -name s_axi $saxi }
    }
  }
}
