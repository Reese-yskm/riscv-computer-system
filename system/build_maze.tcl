set root [file dirname [file normalize [info script]]]
set out "$root/system.runs/impl_1"
open_project "$root/system.xpr"
reset_run synth_1
launch_runs impl_1 -to_step route_design -jobs 4
wait_on_run impl_1
if {![string match "*route_design Complete*" [get_property STATUS [get_runs impl_1]]]} {error "Routing failed"}
open_run impl_1
set sys_clock [get_clocks -of_objects [get_pins u_clock_reset/u_system_global/O]]
if {[llength $sys_clock] != 1 || abs([get_property PERIOD $sys_clock] - 20.0) > 0.001} {error "Expected a timed 50 MHz system clock"}
report_timing_summary -file "$out/timing.rpt"
if {[llength [get_timing_paths -delay_type min_max -max_paths 1 -slack_lesser_than 0]]} {error "Routed timing failed"}
write_bitstream -force "$out/maze_vga_50mhz.bit"
