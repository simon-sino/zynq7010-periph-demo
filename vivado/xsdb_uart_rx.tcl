# xsdb_uart_rx.tcl - read UART1 SR and RX FIFO
connect
targets 2
stop
puts "SR: [mrd 0xE000102C 1]"
puts "FIFO: [mrd 0xE0001030 1]"
puts "RX_DONE"
