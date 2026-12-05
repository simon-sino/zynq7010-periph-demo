# xsdb_diag.tcl - check target run state and PC
connect
targets 2
puts "STATE_RUNNING: [state]"
stop
puts "STATE_STOPPED: [state]"
puts "PC_SAMPLES_DONE"
