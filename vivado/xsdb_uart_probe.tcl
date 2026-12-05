# xsdb_uart_probe.tcl - read UART1 config while app runs
connect
targets 2
puts "CR: [mrd 0xE0001000 1]"
puts "MR: [mrd 0xE0001004 1]"
puts "DIV: [mrd 0xE0001008 1]"
puts "SR: [mrd 0xE000102C 1]"
puts "FIFO: [mrd 0xE0001030 1]"
puts "LCR: [mrd 0xE000100C 1]"
after 30000
puts "PROBE_END"
