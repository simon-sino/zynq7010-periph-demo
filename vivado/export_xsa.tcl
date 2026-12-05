# Export a hardware platform (XSA) for PetaLinux from the existing project.
# Run:  vivado -mode batch -source export_xsa.tcl
set proj "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynq7010_periph_demo.xpr"
set out  "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/zynqmini.xsa"

open_project $proj
puts "PROJECT_OPENED: [current_project]"

# make sure the BD outputs and the implementation bitstream exist
set bds [get_files -quiet *.bd]
puts "BDS: $bds"
if {$bds ne ""} {
    foreach bd $bds {
        if {[catch {generate_target all $bd} e]} { puts "GEN_WARN: $e" }
    }
}

set impl [get_property PROGRESS [get_runs impl_1]]
puts "IMPL_PROGRESS: $impl"
if {$impl ne "100%"} {
    if {[catch {launch_runs impl_1 -to_step write_bitstream -jobs 8} e]} { puts "RUN_WARN: $e" }
    wait_on_run impl_1
}

if {[catch {write_hw_platform -fixed -include_bit -force $out} e]} {
    puts "XSA_FAIL: $e"
} else {
    puts "XSA_OK: $out"
}
puts "XSA_SIZE: [file size $out]"
close_project
