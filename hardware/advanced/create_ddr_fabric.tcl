# Rebuildable DDR subsystem. No synthesis, software build or bitstream command.
set here [file dirname [file normalize [info script]]]
set root [file normalize "$here/../.."]
if {[current_project -quiet] eq ""} {
    create_project ddr_ip_build "$root/system/ddr_ip_build" -part xc7a100tcsg324-1 -force
}
create_bd_design ddr_fabric
set_property target_language Verilog [current_project]
foreach {name freq} {cpu_clk 50000000 scan_clk 40000000 ref_clk 200000000} {
    create_bd_port -dir I -type clk -freq_hz $freq $name
}
set rst [create_bd_port -dir I -type rst resetn]
set_property CONFIG.POLARITY ACTIVE_LOW $rst
foreach n {cpu_resetn scan_resetn} {
    set p [create_bd_port -dir I -type rst $n]
    set_property CONFIG.POLARITY ACTIVE_LOW $p
}
create_bd_port -dir O ready
foreach {name clk} {CPU_AXI cpu_clk SCAN_AXI scan_clk} {
    set p [create_bd_intf_port -mode Slave -vlnv xilinx.com:interface:aximm_rtl:1.0 $name]
    set_property -dict [list CONFIG.PROTOCOL AXI4 CONFIG.ADDR_WIDTH 32 CONFIG.DATA_WIDTH 64 CONFIG.ID_WIDTH 4 CONFIG.HAS_BURST 1 CONFIG.HAS_LOCK 1 CONFIG.HAS_CACHE 1 CONFIG.HAS_PROT 1 CONFIG.HAS_QOS 1 CONFIG.HAS_REGION 0 CONFIG.NUM_READ_OUTSTANDING 1 CONFIG.NUM_WRITE_OUTSTANDING 1 CONFIG.SUPPORTS_NARROW_BURST 1] $p
    set_property CONFIG.ASSOCIATED_BUSIF $name [get_bd_ports $clk]
    set_property CONFIG.ASSOCIATED_RESET [expr {$clk eq "cpu_clk" ? "cpu_resetn" : "scan_resetn"}] [get_bd_ports $clk]
}
set mig [create_bd_cell -type ip -vlnv xilinx.com:ip:mig_7series:4.2 mig]
set_property -dict [list CONFIG.XML_INPUT_FILE "$here/nexysa7_ddr2.prj" CONFIG.RESET_BOARD_INTERFACE Custom CONFIG.MIG_DONT_TOUCH_PARAM Custom] $mig
set ic [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 fabric]
set_property -dict [list CONFIG.NUM_SI 2 CONFIG.NUM_MI 1] $ic
set rs [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 ui_reset]

connect_bd_intf_net [get_bd_intf_ports CPU_AXI] [get_bd_intf_pins fabric/S00_AXI]
connect_bd_intf_net [get_bd_intf_ports SCAN_AXI] [get_bd_intf_pins fabric/S01_AXI]
connect_bd_intf_net [get_bd_intf_pins fabric/M00_AXI] [get_bd_intf_pins mig/S_AXI]
make_bd_intf_pins_external [get_bd_intf_pins mig/DDR2]
connect_bd_net [get_bd_ports cpu_clk] [get_bd_pins fabric/S00_ACLK]
connect_bd_net [get_bd_ports scan_clk] [get_bd_pins fabric/S01_ACLK]
connect_bd_net [get_bd_ports ref_clk] [get_bd_pins mig/sys_clk_i]
connect_bd_net [get_bd_ports resetn] [get_bd_pins mig/sys_rst] [get_bd_pins ui_reset/ext_reset_in]
connect_bd_net [get_bd_ports cpu_resetn] [get_bd_pins fabric/S00_ARESETN]
connect_bd_net [get_bd_ports scan_resetn] [get_bd_pins fabric/S01_ARESETN]
connect_bd_net [get_bd_pins mig/ui_clk] [get_bd_pins fabric/ACLK] [get_bd_pins fabric/M00_ACLK] [get_bd_pins ui_reset/slowest_sync_clk]
connect_bd_net [get_bd_pins mig/mmcm_locked] [get_bd_pins ui_reset/dcm_locked]
connect_bd_net [get_bd_pins mig/ui_clk_sync_rst] [get_bd_pins ui_reset/aux_reset_in]
connect_bd_net [get_bd_pins ui_reset/peripheral_aresetn] [get_bd_pins mig/aresetn] [get_bd_pins fabric/ARESETN] [get_bd_pins fabric/M00_ARESETN]
connect_bd_net [get_bd_pins mig/init_calib_complete] [get_bd_ports ready]
foreach n {CPU_AXI SCAN_AXI} {
    create_bd_addr_seg -range 0x08000000 -offset 0x80000000 [get_bd_addr_spaces $n] [get_bd_addr_segs mig/memmap/memaddr] SEG_DDR_$n
}
validate_bd_design
save_bd_design
generate_target all [get_files ddr_fabric.bd]
make_wrapper -files [get_files ddr_fabric.bd] -top -import
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name clk_wiz_ddr
set_property -dict [list CONFIG.PRIM_SOURCE No_buffer CONFIG.PRIM_IN_FREQ 100.000 CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 200.000 CONFIG.CLKOUT2_USED true CONFIG.CLKOUT2_REQUESTED_OUT_FREQ 40.000 CONFIG.NUM_OUT_CLKS 2 CONFIG.USE_RESET false CONFIG.USE_LOCKED true] [get_ips clk_wiz_ddr]
generate_target all [get_ips clk_wiz_ddr]
puts "DDR_FABRIC_GENERATED_WITHOUT_SYNTHESIS"
