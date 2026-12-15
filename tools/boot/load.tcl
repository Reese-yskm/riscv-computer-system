# Vivado 2020.2 Hardware Manager: program the showcase bit, then source this file.
# No reset of the FPGA, MIG or CPU. Keep the board at the MyOS prompt.
namespace eval ::myos {
    variable root [file join [file dirname [file normalize [info script]]] pack]
    variable master
    variable reverse 1
    variable serial 0
}
proc ::myos::hexdata {bytes} {
    variable reverse
    # Little endian bytes -> one packed hexadecimal AXI transaction.
    binary scan $bytes h* hex
    if {$reverse} {return [string reverse $hex]}
    set words {}
    foreach word [regexp -all -inline {.{16}} $hex] {
        lappend words [string reverse $word]
    }
    return [join $words ""]
}
proc ::myos::transaction {address bytes} {
    variable master
    variable serial
    set name myos_[incr serial]
    set args [list -address [format %08X $address] -burst INCR]
    if {[string length $bytes]} {
        lappend args -type WRITE -len [expr {[string length $bytes]/8}] -data [hexdata $bytes]
    } else {
        lappend args -type READ -len 1
    }
    # A cancelled source can leave this name behind. Reuse it on retry.
    set txn [create_hw_axi_txn -force $name $master {*}$args]
    set result ""
    set code [catch {
        run_hw_axi $txn
        if {![string length $bytes]} {
            set result [string tolower [string map {_ ""} [get_property DATA $txn]]]
        }
    } why]
    delete_hw_axi_txn $txn
    if {$code} {error "JTAG AXI at [format %08X $address]: $why"}
    return $result
}
proc ::myos::check {addr bytes} {
    binary scan $bytes h16 hex
    set expected [string reverse $hex]
    set got [transaction $addr ""]
    if {$got ne $expected} {error "Readback [format %08X $addr]: expected $expected, got $got"}
}
proc ::myos::send {file base} {
    set fd [open $file rb]
    set size [file size $file]
    set code [catch {
        for {set offset 0} {$offset<$size} {incr offset 2048} {
            set data [read $fd 2048]
            set n [string length $data]
            if {!$n || ($n%8)} {error "Short pack read"}
            set addr [expr {$base+$offset}]
            transaction $addr $data
            if {($offset%4194304)==0 || $offset+$n==$size} {
                check $addr $data
                check [expr {$addr+$n-8}] [string range $data end-7 end]
                puts "[file tail $file] [expr {$offset+$n}] / $size"
            }
        }
    } why]
    close $fd
    if {$code} {error $why}
}
proc ::myos::load {} {
    variable master
    variable reverse
    variable root
    set master [get_hw_axis -quiet -of_objects [current_hw_device]]
    if {[llength $master]!=1} {error "Select the programmed MyOS device and refresh it first."}
    set fd [open [file join $root index.bin] rb]
    set index [read $fd]
    close $fd
    binary scan $index i8 fields
    if {[string length $index]!=4096 || [lindex $fields 0]!=0x31534f4d ||
        [lrange $fields 2 7] ne {60 450 1323000 15 44100 1} ||
        [file size [file join $root frames.bin]]!=[lindex $fields 1] ||
        [lindex $fields 1]>0x6000000 || [file size [file join $root pcm.bin]]!=2646016} {
        error "Invalid MyOS pack"
    }
    set start [clock seconds]
    reset_hw_axi $master
    transaction 0x87f00000 [binary format x8]
    # Determine the burst word order with an independent single-beat read.
    set probe [binary format H* 0123456789abcdef23456789abcdef01]
    set reverse 1
    transaction 0x87f01000 $probe
    if {[catch {check 0x87f01000 $probe}]} {
        set reverse 0
        transaction 0x87f01000 $probe
        check 0x87f01000 $probe
    }
    send [file join $root frames.bin] 0x80000000
    send [file join $root pcm.bin] 0x87c00000
    # Publish the signature only after all payload and index writes succeed.
    set tmp [string replace $index 0 7 [binary format x8]]
    transaction 0x87f00000 [string range $tmp 0 2047]
    transaction 0x87f00800 [string range $tmp 2048 end]
    check 0x87f00020 [string range $index 32 39]
    transaction 0x87f00000 [string range $index 0 7]
    check 0x87f00000 $index
    puts "MyOS ready in [expr {[clock seconds]-$start}] s. Replay with BTND or boot."
}
if {![info exists ::myos::library_only] || !$::myos::library_only} {::myos::load}
