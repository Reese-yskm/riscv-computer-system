set here [file dirname [file normalize [info script]]]
set release [file normalize "$here/../release"]
file mkdir $release
open_project "$here/system.xpr"
update_compile_order -fileset sources_1
reset_run synth_1
launch_runs impl_1 -to_step route_design -jobs 8
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
if {![string match "*route_design Complete*" $status]} { error "Routing failed: $status" }
open_run impl_1
report_timing_summary -file "$release/timing.rpt"
report_utilization -file "$release/utilization.rpt"
set clk [get_clocks -of_objects [get_pins u_clock_reset/u_system_global/O]]
if {[llength $clk] != 1 || abs([get_property PERIOD $clk] - 20.0) > 0.001} {
    error "Expected the 50 MHz system clock"
}
if {[llength [get_timing_paths -delay_type min_max -slack_lesser_than 0 -max_paths 1]]} {
    error "Negative timing slack. See timing.rpt."
}
write_bitstream -force "$release/MyOS_Maze_AV.bit"
write_debug_probes -force "$release/MyOS_Maze_AV.ltx"
puts "MYOS_MAZE_AV_BITSTREAM_READY"
