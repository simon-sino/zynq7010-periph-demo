# xsdb_uart_con.tcl - resume the core (app continues from inbyte loop)
connect
targets 2
catch {stop}
con
puts "CORE_RUNNING"
