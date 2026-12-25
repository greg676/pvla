# Program first-batch Pt V2 (xc7a100tfgg484) SRAM from a .bit.
# Never SPI flash / QSPI / .mcs / write_cfgmem.
#
#   vivado -mode batch -source tcl/program_ram.tcl -tclargs \
#     bitstreams/pvla_pt_alpha_top.bit

if {$argc < 1} {
    puts "usage: vivado -mode batch -source tcl/program_ram.tcl -tclargs <file.bit>"
    puts "RAM only — will not write SPI flash / .mcs."
    exit 1
}

set bitfile [file normalize [lindex $argv 0]]
if {![file exists $bitfile]} {
    puts "error: bitstream not found: $bitfile"
    exit 1
}
if {![string match -nocase *.bit $bitfile]} {
    puts "error: SRAM load requires a .bit path (got $bitfile)"
    puts "RAM only — will not write SPI flash / .mcs."
    exit 1
}
if {[string match -nocase *.mcs $bitfile] || [string match -nocase *.bin $bitfile]} {
    puts "error: refusing non-SRAM image $bitfile"
    exit 1
}

puts "Programming FPGA RAM (not flash)"
puts "  bit  : $bitfile"
puts "  part : xc7a100tfgg484 (first-batch Pt V2 / PT_ALPHA)"

open_hw_manager
connect_hw_server
open_hw_target

set device [lindex [get_hw_devices] 0]
if {$device eq ""} {
    puts "error: no hw_device (board disconnected?)"
    close_hw_manager
    exit 1
}

set part [get_property PART $device]
if {![string match -nocase *xc7a100t* $part]} {
    puts "error: expected xc7a100tfgg484, got PART=$part device=$device"
    close_hw_manager
    exit 1
}

current_hw_device $device
set_property PROGRAM.FILE $bitfile $device
program_hw_devices $device
refresh_hw_device $device

puts "PROGRAM_OK  device=$device  part=$part  (RAM, not flash)"
close_hw_manager
