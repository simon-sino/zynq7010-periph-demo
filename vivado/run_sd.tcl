# run_sd.tcl - reset APU, ps7_init, download the SD-diagnostic ELF and run it
connect
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
after 200
catch {stop}
rst -processor
after 300
source "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_app/_ide/psinit/ps7_init.tcl"
ps7_init
puts "PS7_INIT_DONE"
after 200
dow "C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/demo_app/src/build/demo_app.elf"
puts "DOWNLOAD_DONE"
after 500
con
puts "RUNNING"
after 40000
catch {stop}
puts "PC_AFTER_40S=[rrd pc]"
