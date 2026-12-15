# Source in the open MyOS Vivado project to restore the NES files and compile order.
proc register_myos_nes_sources {source_root} {
    set design_files {
        sources_1/new/nes_hardware.v
        sources_1/new/nes_core/MicroCode.v
        sources_1/new/nes_core/apu.v
        sources_1/new/nes_core/cpu.v
        sources_1/new/nes_core/nes.v
        sources_1/new/nes_core/nrom.v
        sources_1/new/nes_core/ppu.v
    }
    set tests {sim_1/new/tb_fetch_throughput.sv sim_1/new/tb_nes_hardware.sv}
    foreach fileset {sources_1 sim_1} files [list $design_files $tests] {
        set registered [get_files -quiet -of_objects [get_filesets $fileset]]
        foreach relative $files {
            set path [file normalize [file join $source_root $relative]]
            if {![file isfile $path]} {error "Missing source file: $path"}
            if {[lsearch -exact -nocase $registered $path] < 0} {
                add_files -norecurse -fileset $fileset $path
            }
        }
    }
    update_compile_order -fileset sources_1
    set order [get_files -compile_order sources -used_in synthesis -of_objects [get_filesets sources_1]]
    foreach relative $design_files {
        set path [file normalize [file join $source_root $relative]]
        if {[lsearch -exact -nocase $order $path] < 0} {error "Missing from synthesis compile order: $path"}
    }
    puts "NES source registration OK: [llength $design_files] files in synthesis compile order."
}

register_myos_nes_sources [file join [file dirname [file normalize [info script]]] system.srcs]
