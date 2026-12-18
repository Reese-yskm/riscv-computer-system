# The hardware top enables DDR; these endpoints must exist after synthesis.
# Use XDC-supported timing commands only (no Tcl control flow).
# Only the first stages of explicitly synchronized single-bit crossings are false paths.
# AXI asynchronous FIFOs and MIG retain their vendor-generated constraints.
set video_sync_cells [get_cells -quiet -hier -regexp {.*(ack_sync|active_sync|under_sync|request_sync|ready_sync|ddr_ready_sync)_reg\[0\]}]
set_false_path -to [get_pins -of_objects $video_sync_cells -filter {REF_PIN_NAME == D}]

# Bundled configuration stays stable from request until acknowledgement.
# Bound routing below one pixel cycle (25 ns); do not false-path the payload bus.
set video_payload_from [get_cells -quiet -hier -filter {NAME =~ *u_ddr_video/payload_base_reg* || NAME =~ *u_ddr_video/payload_enable_reg* || NAME =~ *u_ddr_video/payload_maze_2x_reg*}]
set video_payload_to [get_cells -quiet -hier -filter {NAME =~ *u_ddr_video/base_pixel_reg* || NAME =~ *u_ddr_video/enable_pixel_reg* || NAME =~ *u_ddr_video/maze_2x_pixel_reg*}]
set_max_delay 20.0 -datapath_only -from $video_payload_from -to $video_payload_to

# Gray frame counter changes one bit at a time; preserve that property in routing.
set video_gray_from [get_cells -quiet -hier -filter {NAME =~ *u_ddr_video/frame_gray_reg*}]
set video_gray_to [get_cells -quiet -hier -filter {NAME =~ *u_ddr_video/frame_gray_s1_reg*}]
set_max_delay 20.0 -datapath_only -from $video_gray_from -to $video_gray_to
set_bus_skew 20.0 -from $video_gray_from -to $video_gray_to

# NES mode and controller state synchronize from the system clock.
# The first stages are the only endpoints excluded from normal timing.
set nes_sync_cells [get_cells -quiet -hier -regexp {.*u_nes/(run_sync|visible_sync|running_sync)_reg\[0\]|.*u_nes/controls_meta_reg\[[0-9]+\]}]
set_false_path -to [get_pins -of_objects $nes_sync_cells -filter {REF_PIN_NAME == D}]
