# Refresh after reopening system.xpr. Does not launch synthesis or implementation.
set here [file dirname [file normalize [info script]]]
set root [file normalize "$here/../.."]
if {[current_project -quiet] eq ""} {open_project "$root/system/system.xpr"}
foreach n {clk_wiz_sys clk_wiz_ddr} {
    set_property CONFIG.PRIM_SOURCE No_buffer [get_ips $n]
    generate_target all [get_ips $n]
    set runs [get_runs -quiet ${n}_synth_1]
    if {[llength $runs]} {reset_run $runs}
}
reset_run synth_1
puts "CLOCK_IP_REFRESHED_RELAUNCH_SYNTHESIS_REQUIRED"
