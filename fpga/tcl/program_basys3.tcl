# ==============================================================================
# program_basys3.tcl
# Nap bitstream voicebridge_top.bit vao Digilent Basys 3 va DONG target ngay
# de giai phong cong USB-UART (COM) cho server Python.
# ==============================================================================

set bit_file [expr {[llength $argv] >= 1 ? [file normalize [lindex $argv 0]] : "F:/Vivado/Projects/Voicebridge/bitstream/voicebridge_top.bit"}]

if {![file exists $bit_file]} {
    puts stderr "ERROR: Khong tim thay bitstream: $bit_file"
    exit 2
}

puts "=== Flashing Basys 3 ==="
puts "Bitstream: $bit_file"

open_hw_manager
connect_hw_server -allow_non_jtag

set targets [get_hw_targets -quiet */xilinx_tcf/Digilent/*]
if {[llength $targets] == 0} {
    set targets [get_hw_targets -quiet]
}
if {[llength $targets] == 0} {
    puts stderr "ERROR: Khong tim thay mach Basys 3! Hay kiem tra cap micro-USB va cong tac nguon."
    catch { disconnect_hw_server }
    catch { close_hw_manager }
    exit 3
}

current_hw_target [lindex $targets 0]
open_hw_target

set devs [get_hw_devices -quiet xc7a35t*]
if {[llength $devs] == 0} {
    puts stderr "ERROR: Khong tim thay FPGA xc7a35t tren target."
    catch { close_hw_target }
    catch { disconnect_hw_server }
    catch { close_hw_manager }
    exit 4
}

set dev [lindex $devs 0]
current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev
set_property PROGRAM.FILE $bit_file $dev
program_hw_devices $dev
refresh_hw_device $dev

puts "\[SUCCESS\] Da nap thanh cong $bit_file vao $dev"

# Dong ngay de giai phong cong COM cho Python
catch { close_hw_target }
catch { disconnect_hw_server }
catch { close_hw_manager }
exit 0
