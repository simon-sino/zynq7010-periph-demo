# xsdb_mrd.tcl - read OCM memory at PC/LR to identify resident code
connect
targets 2
stop
puts "MEM_8A40: [mrd 0x8a40 12]"
puts "MEM_64A0: [mrd 0x64a0 8]"
puts "MEM_0: [mrd 0x0 4]"
puts "MEM_100: [mrd 0x100 4]"
puts "MRD_DONE"
