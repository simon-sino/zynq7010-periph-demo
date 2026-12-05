# xsdb_run_fsbl.tcl - session 1: download and run FSBL (does full PS init incl. DDR)
connect
targets 2
rst -processor
dow "C:/Users/Simon/Documents/Zynq/Test/vitis/platform/zynq_fsbl/build/fsbl.elf"
con
