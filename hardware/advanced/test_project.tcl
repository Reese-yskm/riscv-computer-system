# Run from Vivado Tcl console: source hardware/advanced/test_project.tcl
# Only exports/elaborates/simulates RTL. Never runs synthesis or builds software.
set here [file dirname [file normalize [info script]]]
set root [file normalize "$here/../.."]
if {[current_project -quiet] eq ""} {open_project "$root/system/system.xpr"}
foreach top {tb_ddr_fabric tb_system} {
    set_property top $top [get_filesets sim_1]
    launch_simulation -simset sim_1 -mode behavioral
    run all
    close_sim
}
set_property top tb_system [get_filesets sim_1]
