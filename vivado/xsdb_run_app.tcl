# xsdb_run_app.tcl - session 2: stop FSBL loop, download and run the DDR test app
connect
targets 2
stop
dow "C:/Users/Simon/Documents/Zynq/Test/vitis/zynq_dram_test/build/zynq_dram_test.elf"
con
