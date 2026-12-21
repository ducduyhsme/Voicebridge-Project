# ==============================================================================
# create_and_build_project.tcl
# 1) Tao project Vivado 2025.2 day du tai F:/Vivado/Projects/Voicebridge/vivado_proj
# 2) Chay in-process synth -> opt -> place -> route -> write_bitstream (tranh
#    loi crash tien trinh con khi exit cua Vivado 2025.2 tren Windows).
# ==============================================================================

set script_dir [file dirname [file normalize [info script]]]
set fpga_root  [file normalize [file join $script_dir ".."]]
set ws_root    [file normalize [file join $fpga_root ".."]]
set proj_dir   [file join $ws_root "vivado_proj"]
set report_dir [file join $ws_root "reports"]
set bit_dir    [file join $ws_root "bitstream"]
set proj_name  "voicebridge_fpga"
set top_mod    "voicebridge_top"
set part_name  "xc7a35tcpg236-1"

file mkdir $proj_dir
file mkdir $report_dir
file mkdir $bit_dir
file mkdir [file join $fpga_root "build"]

puts "=== VoiceBridge Vivado 2025.2 Build ==="
puts "FPGA Source Root : $fpga_root"
puts "Project Dir      : $proj_dir"
puts "Part             : $part_name"

# 1) Tao va luu GUI project (.xpr) day du file RTL / XDC / Sim
create_project -force $proj_name $proj_dir -part $part_name
set rtl_files [lsort [glob -nocomplain [file join $fpga_root "rtl" "*.v"]]]
set xdc_files [lsort [glob -nocomplain [file join $fpga_root "constraints" "*.xdc"]]]
set sim_files [lsort [glob -nocomplain [file join $fpga_root "sim" "tb_*.v"]]]

add_files -fileset sources_1 -norecurse $rtl_files
import_files -fileset sources_1 -force $rtl_files
if {[llength $xdc_files] > 0} {
    add_files -fileset constrs_1 -norecurse $xdc_files
    import_files -fileset constrs_1 -force $xdc_files
}
if {[llength $sim_files] > 0} {
    add_files -fileset sim_1 -norecurse $sim_files
    import_files -fileset sim_1 -force $sim_files
}
set_property top $top_mod [get_filesets sources_1]
set_property top tb_voicebridge_top [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
close_project

# 2) Build in-process de tao bitstream sach se & on dinh
foreach f $rtl_files { read_verilog [list $f] }
foreach f $xdc_files { read_xdc [list $f] }

puts "\n--- [1/5] synth_design ---"
synth_design -top $top_mod -part $part_name
write_checkpoint -force [file join $report_dir "${top_mod}_post_synth.dcp"]
report_utilization -file [file join $report_dir "util_synth.rpt"]

puts "\n--- [2/5] opt_design ---"
opt_design

puts "\n--- [3/5] place_design ---"
place_design

puts "\n--- [4/5] route_design ---"
route_design
write_checkpoint -force [file join $report_dir "${top_mod}_post_route.dcp"]
report_timing_summary -file [file join $report_dir "timing_summary.rpt"]
report_utilization    -file [file join $report_dir "utilization.rpt"]
report_drc            -file [file join $report_dir "drc.rpt"]

set worst_setup [get_timing_paths -max_paths 1 -setup -quiet]
if {[llength $worst_setup] > 0} {
    puts "WNS = [get_property SLACK [lindex $worst_setup 0]] ns"
}
set worst_hold [get_timing_paths -max_paths 1 -hold -quiet]
if {[llength $worst_hold] > 0} {
    puts "WHS = [get_property SLACK [lindex $worst_hold 0]] ns"
}

puts "\n--- [5/5] write_bitstream ---"
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]

set bit_dst_f [file join $bit_dir "${top_mod}.bit"]
set bit_dst_b [file join $fpga_root "build" "${top_mod}.bit"]
write_bitstream -force $bit_dst_f
file copy -force $bit_dst_f $bit_dst_b

puts "\n\[SUCCESS\] Bitstream generated:"
puts "  $bit_dst_f"
puts "  $bit_dst_b"
exit 0
