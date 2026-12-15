# Run from Vivado Hardware Manager while MyOS is at the terminal.
set ::myos_mario_dir [file dirname [file normalize [info script]]]
namespace eval ::myos {}
set ::myos::library_only 1
source [file join $::myos_mario_dir ../../tools/boot/load.tcl]
set ::myos::library_only 0
set ::myos::master [get_hw_axis -quiet -of_objects [current_hw_device]]
if {[llength $::myos::master]!=1} {error "Select a programmed MyOS device with JTAG AXI."}
set f [open [file join $::myos_mario_dir build/index.bin] rb]
set header [read $f]
close $f
binary scan $header i4 fields
if {[string length $header]!=16 || [lindex $fields 0]!=0x4d415202 ||
    [lindex $fields 1]<40976 || [lindex $fields 1]>0x100000 ||
    [file size [file join $::myos_mario_dir build/mario.bin]]!=[lindex $fields 1]} {error "Build mario first."}
reset_hw_axi $::myos::master
::myos::transaction 0x87f02000 [binary format x8]
set ::myos::reverse 1
set probe [binary format H* 0123456789abcdef23456789abcdef01]
::myos::transaction 0x87f02010 $probe
if {[catch {::myos::check 0x87f02010 $probe}]} {
 set ::myos::reverse 0
 ::myos::transaction 0x87f02010 $probe
 ::myos::check 0x87f02010 $probe
}
# Reject an already loaded legacy pack occupying the application region.
set boot_header [::myos::transaction 0x87f00000 ""]
if {[string length $boot_header]==16 && [string range $boot_header 8 15] eq "31534f4d" &&
    [scan [string range $boot_header 0 7] %x] > 0x06000000} {
    error "Loaded wallpaper overlaps Mario. Reset/reload the current wallpaper pack first."
}
set begin [clock seconds]
::myos::send [file join $::myos_mario_dir build/mario.bin] 0x86000000
::myos::transaction 0x87f02008 [string range $header 8 15]
::myos::check 0x87f02008 [string range $header 8 15]
::myos::transaction 0x87f02000 [string range $header 0 7]
::myos::check 0x87f02000 $header
puts "Mario loaded in [expr {[clock seconds]-$begin}] s. Type mario at the terminal."
