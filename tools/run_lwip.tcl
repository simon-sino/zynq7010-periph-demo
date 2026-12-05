connect
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}
rst -processor
after 300
source "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_platform/export/demo_platform/hw/sdt/ps7_init.tcl"
ps7_init
ps7_post_config
fpga -file "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vivado/design_1_wrapper.bit"
dow "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/lwip_app/build/lwip_app.elf"
puts "LWIP_APP_READY"
after 200
con
puts "RUNNING"
