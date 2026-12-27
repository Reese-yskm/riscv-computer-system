set here [file dirname [file normalize [info script]]]
set output [file normalize "$here/../release/local-build"]
if {[info exists ::env(MYOS_BITSTREAM_OUTPUT)] && $::env(MYOS_BITSTREAM_OUTPUT) ne ""} {
    set output [file normalize $::env(MYOS_BITSTREAM_OUTPUT)]
}
file mkdir $output
open_project "$here/system.xpr"
source "$here/register_nes_sources.tcl"
reset_run synth_1
launch_runs impl_1 -to_step route_design -jobs 8
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
if {![string match "*route_design Complete*" $status]} { error "Routing failed: $status" }
open_run impl_1
report_timing_summary -file "$output/timing.rpt"
report_utilization -file "$output/utilization.rpt"
if {[llength [get_timing_paths -delay_type min_max -slack_lesser_than 0 -max_paths 1]]} {
    error "Negative timing slack. See $output/timing.rpt."
}
write_bitstream -force "$output/MyOS_NexysA7_100T.bit"
write_debug_probes -force "$output/MyOS_NexysA7_100T.ltx"
puts "MyOS bitstream ready in $output"
