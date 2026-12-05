# xsdb_pc.tcl - read PC/LR/SP to identify what is running
connect
targets 2
stop
puts "PC: [rrd pc]"
puts "LR: [rrd lr]"
puts "SP: [rrd sp]"
puts "R0: [rrd r0]"
puts "REGS_DONE"
