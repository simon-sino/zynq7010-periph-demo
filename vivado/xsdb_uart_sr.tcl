# xsdb_uart_sr.tcl - read UART1 SR only
connect
targets 2
catch {stop}
puts "SR: [mrd 0xE000102C 1]"
puts "SR_DONE"
