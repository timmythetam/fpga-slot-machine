# create_project.tcl - build the Zybo Z7-10 slot machine in Vivado.
#
#   vivado -mode batch -source scripts/create_project.tcl              ;# project only
#   vivado -mode batch -source scripts/create_project.tcl -tclargs build ;# + bitstream
#
# Or in the Vivado Tcl console:  cd <repo>; source scripts/create_project.tcl
#
# Needs assets/rom/{cherry,heart,seven}_rgb565.mem (python tools/convert_sprites.py).

set root [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $root vivado]
set part xc7z010clg400-1

foreach f {cherry heart seven} {
  if {![file exists [file join $root assets rom ${f}_rgb565.mem]]} {
    error "assets/rom/${f}_rgb565.mem missing - run: python tools/convert_sprites.py"
  }
}

create_project slot_machine $proj_dir -part $part -force
set_property target_language VHDL [current_project]

set sources {
  slot_pkg clock_enable button_debounce prng mode_controller reel_controller
  payout_calculator credit_manager slot_machine_controller slot_game
  spi_master lcd_init lcd_driver font_rom sprite_rom graphics_engine
  display_manager top_level
}
foreach s $sources {
  add_files -norecurse [file join $root src $s.vhd]
}
set_property file_type {VHDL 2008} [get_files *.vhd]
add_files -norecurse [glob [file join $root assets rom *.mem]]
add_files -fileset constrs_1 -norecurse [file join $root constraints zybo_z7_10.xdc]
set_property top top_level [current_fileset]

# Absolute paths for the sprite ROM init files (read with textio at synthesis)
set rom [file join $root assets rom]
set_property generic [list \
  "CHERRY_FILE=\"[file join $rom cherry_rgb565.mem]\"" \
  "HEART_FILE=\"[file join $rom heart_rgb565.mem]\"" \
  "SEVEN_FILE=\"[file join $rom seven_rgb565.mem]\""] [current_fileset]

# Simulation set: testbenches (run with xsim or use scripts/run_sim.sh + GHDL)
foreach tb [glob [file join $root tb *.vhd]] {
  add_files -fileset sim_1 -norecurse $tb
}
set_property file_type {VHDL 2008} [get_files -of_objects [get_filesets sim_1] *.vhd]
set_property top tb_slot_machine [get_filesets sim_1]

puts "Project created in $proj_dir"

if {[lindex $argv 0] eq "build"} {
  launch_runs synth_1 -jobs 4
  wait_on_run synth_1
  open_run synth_1
  report_utilization -file [file join $proj_dir utilization_synth.txt]
  launch_runs impl_1 -to_step write_bitstream -jobs 4
  wait_on_run impl_1
  open_run impl_1
  report_utilization    -file [file join $proj_dir utilization_impl.txt]
  report_timing_summary -file [file join $proj_dir timing_summary.txt]
  set bit [glob -nocomplain [file join $proj_dir slot_machine.runs impl_1 *.bit]]
  if {$bit eq ""} { error "bitstream not generated - check the run logs" }
  file copy -force $bit [file join $root slot_machine.bit]
  puts "Bitstream: [file join $root slot_machine.bit]"
}
