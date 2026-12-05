# xsdb_run_test.tcl - run the Test project's DDR test app via XSDB
# flow: connect -> select Cortex-A9 -> reset -> ps7_init -> download app -> continue
connect
puts "TARGETS_LIST: [targets]"
targets -set -filter {name =~ "Cortex-A9*#0"}
puts "CURRENT: [targets -current]"
rst -processor
puts "RESET_DONE"
source "C:/Users/Simon/Documents/Zynq/Test/vitis/platform/export/platform/hw/ps7_init.tcl"
puts "PS7_INIT_SRC_OK"
ps7_init
puts "PS7_INIT_DONE"
dow "C:/Users/Simon/Documents/Zynq/Test/vitis/zynq_dram_test/build/zynq_dram_test.elf"
puts "DOWNLOAD_DONE"
con
puts "APP_RUNNING_ON_TARGET"
# stay connected so the core keeps running; listen on COM3 meanwhile
after 120000
puts "XSDB_SCRIPT_END"
