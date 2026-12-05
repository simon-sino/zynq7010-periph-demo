# xsdb_run_test4.tcl - download then delayed con, with PC check
connect
targets 2
rst -processor
source "C:/Users/Simon/Documents/Zynq/Test/vitis/platform/export/platform/hw/ps7_init.tcl"
ps7_init
dow "C:/Users/Simon/Documents/Zynq/Test/vitis/zynq_dram_test/build/zynq_dram_test.elf"
puts "DOWNLOAD_DONE"
# hold 8s so the COM3 listener (already running) is definitely in place
after 8000
con
puts "APP_RUNNING_ON_TARGET"
# sample PC 3s later to see where the core is executing
after 3000
catch {stop}
puts "PC: [regs pc]"
puts "STATE: [targets]"
catch {con}
after 120000
puts "XSDB_SCRIPT_END"
