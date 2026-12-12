# Recreate the project with Vivado APIs. Never launches synthesis or simulation.
set here [file dirname [file normalize [info script]]]
set root [file normalize "$here/../.."]
create_project system_advanced "$root/system" -part xc7a100tcsg324-1 -force
set_property target_language Verilog [current_project]
add_files [glob "$root/system/system.srcs/sources_1/new/*.v"]
add_files "$root/system/system.srcs/sources_1/new/soc_defs.vh"
add_files [glob "$root/system/system.srcs/sources_1/imports/*.mem"]
add_files "$root/system/system.srcs/sources_1/imports/lab11/ascii_font.mem"
add_files "$root/system/system.srcs/sources_1/ip/clk_wiz_sys/clk_wiz_sys.xci"
add_files "$root/system/system.srcs/sources_1/ip/clk_wiz_ddr/clk_wiz_ddr.xci"
add_files "$here/ddr_fabric/ddr_fabric.bd"
add_files -fileset constrs_1 [glob "$root/system/system.srcs/constrs_1/imports/vivado/*.xdc"]
add_files -fileset sim_1 [glob "$root/system/system.srcs/sim_1/new/*.*v"]
set_property top system_top [get_filesets sources_1]
set_property top tb_system [get_filesets sim_1]
set_property include_dirs [list "$root/system/system.srcs/sources_1/new"] [get_filesets sources_1]
set_property include_dirs [list "$root/system/system.srcs/sources_1/new"] [get_filesets sim_1]
open_bd_design [get_files ddr_fabric.bd]
foreach {n clk pin} {cpu_resetn cpu_clk S00_ARESETN scan_resetn scan_clk S01_ARESETN} {
    if {[get_bd_ports -quiet $n] eq ""} {
        set p [create_bd_port -dir I -type rst $n]
        set_property CONFIG.POLARITY ACTIVE_LOW $p
        disconnect_bd_net [get_bd_nets -of_objects [get_bd_pins fabric/$pin]] [get_bd_pins fabric/$pin]
        connect_bd_net [get_bd_ports $n] [get_bd_pins fabric/$pin]
    }
    set_property CONFIG.ASSOCIATED_RESET $n [get_bd_ports $clk]
}
set_property CONFIG.XML_INPUT_FILE "$here/nexysa7_ddr2.prj" [get_bd_cells mig]
validate_bd_design
save_bd_design
generate_target all [get_files ddr_fabric.bd]
# Both clock IPs use the single board input buffer in system_top.
foreach n {clk_wiz_sys clk_wiz_ddr} {
    set_property CONFIG.PRIM_SOURCE No_buffer [get_ips $n]
    generate_target all [get_ips $n]
}
set wrapper [make_wrapper -files [get_files ddr_fabric.bd] -top]
file copy -force [lindex $wrapper 0] "$root/system/system.srcs/sources_1/new/ddr_fabric_wrapper.v"
update_compile_order -fileset sources_1
puts "PROJECT_REBUILT_NO_SYNTHESIS_NO_SOFTWARE_BUILD"
close_project
set fd [open "$root/system/system_advanced.xpr" r]
set project_xml [read $fd]
close $fd
set fd [open "$root/system/system.xpr" w]
puts -nonewline $fd [string map {system_advanced.xpr system.xpr} $project_xml]
close $fd
