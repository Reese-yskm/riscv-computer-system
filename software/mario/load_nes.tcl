# Keep the board at the MyOS prompt. Set ::myos_nes_rom to a local iNES file before sourcing.
if {![info exists ::myos_nes_rom]} {error "Set ::myos_nes_rom to your local .nes cartridge first."}
set here [file dirname [file normalize [info script]]]
namespace eval ::myos {}
set ::myos::library_only 1
source [file join $here ../../tools/boot/load.tcl]
set ::myos::library_only 0
set ::myos::master [get_hw_axis -quiet -of_objects [current_hw_device]]
if {[llength $::myos::master]!=1} {error "Select a programmed MyOS device with JTAG AXI."}

set fd [open $::myos_nes_rom rb]
set image [read $fd]
close $fd
if {[binary scan $image a4cccc magic prg chr flags6 flags7]!=5 ||
    $magic ne "NES\x1a" || $prg ni {1 2} || $chr!=1 ||
    ($flags6&0xfc)!=0 || ($flags7&0xfc)!=0 ||
    [string length $image]!=16+$prg*16384+8192} {
    error "Expected iNES 1.0 Mapper 0, 16/32 KiB PRG, 8 KiB CHR, no trainer."
}
reset_hw_axi $::myos::master
set ::myos::reverse 1
set probe [binary format H* 0123456789abcdef23456789abcdef01]
::myos::transaction 0x87e10000 $probe
if {[catch {::myos::check 0x87e10000 $probe}]} {
    set ::myos::reverse 0
    ::myos::transaction 0x87e10000 $probe
    ::myos::check 0x87e10000 $probe
}
::myos::transaction 0x87e00000 [binary format x16]
set size [string length $image]
for {set offset 16} {$offset<$size} {incr offset 2048} {
    ::myos::transaction [expr {0x87e00000+$offset}] [string range $image $offset [expr {$offset+2047}]]
}
::myos::check [expr {0x87e00000+$size-8}] [string range $image end-7 end]
::myos::transaction 0x87e00000 [string range $image 0 15]
::myos::check 0x87e00000 [string range $image 0 7]
puts "NROM cartridge ready. Type mario in MyOS."
