# xsdb_uart_state.tcl - read UART1 registers
connect
targets 2
stop
puts "CR: [mrd 0xE0001000 1]"
puts "MR: [mrd 0xE0001004 1]"
puts "SR: [mrd 0xE000102C 1]"
puts "STATE_DONE"
