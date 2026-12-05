# xsdb_uart_tx.tcl - queue 'A' (0x41) in UART1 TX FIFO (core already stopped)
connect
targets 2
catch {stop}
mwr 0xE0001030 0x41
puts "TX_QUEUED_CR=[mrd 0xE0001000 1] SR=[mrd 0xE000102C 1]"
