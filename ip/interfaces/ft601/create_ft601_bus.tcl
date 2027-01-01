
set dir [file dirname [file normalize [info script]]]

set bus [ipx::create_bus_definition greg676 interface ft601 1.0]
set_property direct_connection true $bus
set_property is_addressable false $bus
set_property max_masters 1 $bus
set_property max_slaves 1 $bus
set_property description "FTDI FT601 32-bit 245 Synchronous FIFO interface" $bus
set_property xml_file_name [file join $dir ft601.xml] $bus
ipx::save_bus_definition $bus

set abs [ipx::create_abstraction_definition greg676 interface ft601_rtl 1.0]
set_property bus_type_vlnv greg676:interface:ft601:1.0 $abs
set_property description "FTDI FT601 32-bit 245 Synchronous FIFO RTL abstraction" $abs
set_property xml_file_name [file join $dir ft601_rtl.xml] $abs

proc add_ft_port {abs name width master_dir slave_dir {kind ""}} {
  set p [ipx::add_bus_abstraction_port $name $abs]
  set_property master_presence required $p
  set_property master_direction $master_dir $p
  set_property master_width $width $p
  set_property slave_presence required $p
  set_property slave_direction $slave_dir $p
  set_property slave_width $width $p
  if {$kind eq "clock"} {
    set_property is_clock true $p
  } elseif {$kind eq "data"} {
    set_property is_data true $p
  }
}

add_ft_port $abs CLK      1  in    out   clock
add_ft_port $abs DATA     32 inout inout data
add_ft_port $abs BE       4  inout inout data
add_ft_port $abs RXF_N    1  in    out
add_ft_port $abs TXE_N    1  in    out
add_ft_port $abs OE_N     1  out   in
add_ft_port $abs RD_N     1  out   in
add_ft_port $abs WR_N     1  out   in
add_ft_port $abs RESET_N  1  out   in
add_ft_port $abs WAKEUP_N 1  out   in

ipx::save_abstraction_definition $abs
puts "DONE_FT601_BUS_GEN"

