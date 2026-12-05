# ---------------------------------------------------------------------------
# build_project.tcl - zynq7010_periph_demo
#
# Full Vivado flow:
#   project + block design (PS7 + AXI interconnect + AXI GPIO x2 + AXI IIC
#   + custom HDMI TX) -> synthesis -> implementation -> bitstream -> XSA
#
# Run:  vivado -mode batch -source build_project.tcl
# ---------------------------------------------------------------------------
set script_dir [file normalize [file dirname [info script]]]
set proj_dir   $script_dir
set proj_name  zynq7010_periph_demo
set part       xc7z010clg400-1

puts "============================================================"
puts " build_project.tcl : $proj_name ($part)"
puts "============================================================"

# ---------------- clean ----------------
file delete -force $proj_dir/$proj_name.srcs
file delete -force $proj_dir/$proj_name.runs
file delete -force $proj_dir/$proj_name.sim
file delete -force $proj_dir/$proj_name.hw
file delete -force $proj_dir/$proj_name.ip_user_files
file delete -force $proj_dir/$proj_name.cache
file delete -force $proj_dir/$proj_name.gen
file delete -force $proj_dir/$proj_name.xpr

create_project $proj_name $proj_dir -part $part -force

# ---------------- design sources ----------------
add_files -norecurse $proj_dir/srcs/hdl/tmds_encoder.v
add_files -norecurse $proj_dir/srcs/hdl/hdmi_timing.v
add_files -norecurse $proj_dir/srcs/hdl/tmds_ser.v
add_files -norecurse $proj_dir/srcs/hdl/hdmi_tx_top.v
add_files -norecurse $proj_dir/srcs/hdl/iobuf.v
add_files -norecurse $proj_dir/srcs/hdl/emio_iobuf.v

# ---------------- constraints ----------------
add_files -fileset constrs_1 -norecurse $proj_dir/constraints/board.xdc

# ---------------- proc_sys_reset IP (instantiated inside hdmi_tx_top.v) ----------------
create_ip -name proc_sys_reset -vendor xilinx.com -library ip -module_name proc_sys_reset_65m
create_ip -name proc_sys_reset -vendor xilinx.com -library ip -module_name proc_sys_reset_325m
generate_target all [get_files -quiet $proj_dir/$proj_name.srcs/sources_1/ip/*/*.xci]

# ---------------- block design ----------------
create_bd_design -dir $proj_dir/$proj_name.srcs/sources_1/bd design_1

create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps_7_0
make_bd_intf_pins_external [get_bd_intf_pins ps_7_0/DDR]
make_bd_intf_pins_external [get_bd_intf_pins ps_7_0/FIXED_IO]

# apply the PS configuration (known-good on this board, taken from the
# user's working Test design, plus M_AXI_GP0 enable and 34-bit EMIO GPIO)
source $proj_dir/ps_config.tcl
if {[catch {set_property -dict $ps_cfg_dict [get_bd_cells ps_7_0]} err]} {
    puts "WARNING: bulk PS config failed: $err"
    puts "applying parameters individually..."
    foreach {k v} $ps_cfg_dict {
        if {[catch {set_property CONFIG.$k $v [get_bd_cells ps_7_0]} e2]} {
            puts "  SKIP $k = $v : $e2"
        }
    }
}
puts "PS configuration applied ([expr [llength $ps_cfg_dict]/2] parameters)"

# The bulk -dict application does not always regenerate the cell
# ports - apply the EMIO GPIO parameters individually so the
# GPIO_I/O/T pins (H2 header) are instantiated on the cell.
set_property CONFIG.PCW_GPIO_EMIO_GPIO_ENABLE 1 [get_bd_cells ps_7_0]
set_property CONFIG.PCW_GPIO_EMIO_GPIO_WIDTH 34 [get_bd_cells ps_7_0]
if {[get_bd_pins ps_7_0/GPIO_I] eq ""} {
    puts "ERROR: EMIO GPIO pins did not appear on ps_7_0"
    exit 1
}

# ---------------- AXI fabric ----------------
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_interconnect_0
set_property -dict [list CONFIG.NUM_MI {3}] [get_bd_cells axi_interconnect_0]

# axi_gpio_0: channel 1 = LED[3:0] output, channel 2 = PL key input
# (note: Vivado 2026.1 renamed C_DUAL_CHANNEL to C_IS_DUAL)
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 axi_gpio_0
set_property -dict [list \
    CONFIG.C_IS_DUAL {1} \
    CONFIG.C_GPIO_WIDTH {4} \
    CONFIG.C_ALL_OUTPUTS {1} \
    CONFIG.C_ALL_INPUTS {0} \
    CONFIG.C_GPIO2_WIDTH {1} \
    CONFIG.C_ALL_OUTPUTS_2 {0} \
    CONFIG.C_ALL_INPUTS_2 {1}] [get_bd_cells axi_gpio_0]

# axi_gpio_1: HDMI test pattern select [3:0]
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 axi_gpio_1
set_property -dict [list \
    CONFIG.C_GPIO_WIDTH {4} \
    CONFIG.C_ALL_OUTPUTS {1} \
    CONFIG.C_ALL_INPUTS {0}] [get_bd_cells axi_gpio_1]

# axi_iic_0: AT24C08 EEPROM
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_iic:2.1 axi_iic_0

# custom HDMI TX + I2C pad buffers + EMIO pad buffers
create_bd_cell -type module -reference hdmi_tx_top hdmi_tx_top_0
create_bd_cell -type module -reference iobuf iobuf_scl
create_bd_cell -type module -reference iobuf iobuf_sda
create_bd_cell -type module -reference emio_iobuf emio_iobuf_0

# Vivado infers clock bus interfaces from the tmds_clk_* port names.
# They carry the 650 Mb/s TMDS serial data (not fabric clocks);
# set FREQ_HZ to satisfy the interface metadata.
foreach p {tmds_clk_p tmds_clk_n} {
    catch {set_property CONFIG.FREQ_HZ 650000000 [get_bd_intf_pins hdmi_tx_top_0/$p]}
}

# ---------------- external ports ----------------
create_bd_port -dir I clk_50m
create_bd_port -dir O -from 3 -to 0 led
create_bd_port -dir I pl_key
create_bd_port -dir IO eeprom_scl
create_bd_port -dir IO eeprom_sda
create_bd_port -dir O tmds_clk_p
create_bd_port -dir O tmds_clk_n
create_bd_port -dir O tmds_d0_p
create_bd_port -dir O tmds_d0_n
create_bd_port -dir O tmds_d1_p
create_bd_port -dir O tmds_d1_n
create_bd_port -dir O tmds_d2_p
create_bd_port -dir O tmds_d2_n
create_bd_port -dir O hdmi_5v_en
# PS EMIO GPIO as ONE 34-bit bidirectional port: the PL-side
# IOBUFs (emio_iobuf_0) merge the PS7 GPIO_I/O/T triple into a
# single pad per bit, so the I/O placer sees 34 cells (not 102).
create_bd_port -dir IO -from 33 -to 0 gpio_emio

# ---------------- nets ----------------
# 50 MHz oscillator into the HDMI TX PLL
connect_bd_net [get_bd_ports clk_50m] [get_bd_pins hdmi_tx_top_0/clk_50m]

# FCLK_CLK0 (50 MHz) to the whole AXI fabric.
# M_AXI_GP0_ACLK must also be driven (BD 41-758 otherwise fails
# because the GP0 master port is enabled for the AXI peripherals).
connect_bd_net [get_bd_pins ps_7_0/FCLK_CLK0] \
    [get_bd_pins ps_7_0/M_AXI_GP0_ACLK] \
    [get_bd_pins axi_interconnect_0/ACLK] \
    [get_bd_pins axi_interconnect_0/S00_ACLK] \
    [get_bd_pins axi_interconnect_0/M00_ACLK] \
    [get_bd_pins axi_interconnect_0/M01_ACLK] \
    [get_bd_pins axi_interconnect_0/M02_ACLK] \
    [get_bd_pins axi_gpio_0/s_axi_aclk] \
    [get_bd_pins axi_gpio_1/s_axi_aclk] \
    [get_bd_pins axi_iic_0/s_axi_aclk]

# FCLK_RESET0_N to the whole AXI fabric and the HDMI TX
connect_bd_net [get_bd_pins ps_7_0/FCLK_RESET0_N] \
    [get_bd_pins axi_interconnect_0/ARESETN] \
    [get_bd_pins axi_interconnect_0/S00_ARESETN] \
    [get_bd_pins axi_interconnect_0/M00_ARESETN] \
    [get_bd_pins axi_interconnect_0/M01_ARESETN] \
    [get_bd_pins axi_interconnect_0/M02_ARESETN] \
    [get_bd_pins axi_gpio_0/s_axi_aresetn] \
    [get_bd_pins axi_gpio_1/s_axi_aresetn] \
    [get_bd_pins axi_iic_0/s_axi_aresetn] \
    [get_bd_pins hdmi_tx_top_0/rst_n]

# AXI
connect_bd_intf_net [get_bd_intf_pins ps_7_0/M_AXI_GP0] [get_bd_intf_pins axi_interconnect_0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M00_AXI] [get_bd_intf_pins axi_gpio_0/S_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M01_AXI] [get_bd_intf_pins axi_gpio_1/S_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M02_AXI] [get_bd_intf_pins axi_iic_0/S_AXI]

# LEDs + PL key + HDMI pattern select
connect_bd_net [get_bd_ports led] [get_bd_pins axi_gpio_0/gpio_io_o]
connect_bd_net [get_bd_ports pl_key] [get_bd_pins axi_gpio_0/gpio2_io_i]
connect_bd_net [get_bd_pins axi_gpio_1/gpio_io_o] [get_bd_pins hdmi_tx_top_0/pattern]

# I2C EEPROM through IOBUF pads
connect_bd_net [get_bd_ports eeprom_scl] [get_bd_pins iobuf_scl/IO]
connect_bd_net [get_bd_ports eeprom_sda] [get_bd_pins iobuf_sda/IO]
connect_bd_net [get_bd_pins axi_iic_0/scl_o] [get_bd_pins iobuf_scl/I]
connect_bd_net [get_bd_pins axi_iic_0/scl_t] [get_bd_pins iobuf_scl/T]
connect_bd_net [get_bd_pins iobuf_scl/O] [get_bd_pins axi_iic_0/scl_i]
connect_bd_net [get_bd_pins axi_iic_0/sda_o] [get_bd_pins iobuf_sda/I]
connect_bd_net [get_bd_pins axi_iic_0/sda_t] [get_bd_pins iobuf_sda/T]
connect_bd_net [get_bd_pins iobuf_sda/O] [get_bd_pins axi_iic_0/sda_i]

# HDMI TMDS differential pairs + 5V enable
connect_bd_net [get_bd_ports tmds_clk_p] [get_bd_pins hdmi_tx_top_0/tmds_clk_p]
connect_bd_net [get_bd_ports tmds_clk_n] [get_bd_pins hdmi_tx_top_0/tmds_clk_n]
connect_bd_net [get_bd_ports tmds_d0_p]  [get_bd_pins hdmi_tx_top_0/tmds_d0_p]
connect_bd_net [get_bd_ports tmds_d0_n]  [get_bd_pins hdmi_tx_top_0/tmds_d0_n]
connect_bd_net [get_bd_ports tmds_d1_p]  [get_bd_pins hdmi_tx_top_0/tmds_d1_p]
connect_bd_net [get_bd_ports tmds_d1_n]  [get_bd_pins hdmi_tx_top_0/tmds_d1_n]
connect_bd_net [get_bd_ports tmds_d2_p]  [get_bd_pins hdmi_tx_top_0/tmds_d2_p]
connect_bd_net [get_bd_ports tmds_d2_n]  [get_bd_pins hdmi_tx_top_0/tmds_d2_n]
connect_bd_net [get_bd_ports hdmi_5v_en] [get_bd_pins hdmi_tx_top_0/hdmi_5v_en]

# EMIO GPIO -> H2 2x20 header (34 pins) through the PL IOBUFs
connect_bd_net [get_bd_pins ps_7_0/GPIO_O] [get_bd_pins emio_iobuf_0/emio_o]
connect_bd_net [get_bd_pins ps_7_0/GPIO_I] [get_bd_pins emio_iobuf_0/emio_i]
connect_bd_net [get_bd_pins ps_7_0/GPIO_T] [get_bd_pins emio_iobuf_0/emio_t]
connect_bd_net [get_bd_ports gpio_emio]   [get_bd_pins emio_iobuf_0/emio_io]

# ---------------- addresses / validate ----------------
assign_bd_address
validate_bd_design
save_bd_design
puts "block design validated and saved"

# ---------------- wrapper ----------------
# get_files with a full path can miss the BD in the project database;
# match by pattern and fall back to the on-disk path.
set bd_file [get_files -quiet *design_1.bd]
if {$bd_file eq ""} {
    set bd_file "$proj_dir/$proj_name.srcs/sources_1/bd/design_1/design_1.bd"
    add_files -norecurse $bd_file
}
puts "bd file: $bd_file"
make_wrapper -files $bd_file -top
# Vivado 2026.1 writes generated BD output into the .gen area.
set wrapper_file "$proj_dir/$proj_name.gen/sources_1/bd/design_1/hdl/design_1_wrapper.v"
if {![file exists $wrapper_file]} {
    set wrapper_file "$proj_dir/$proj_name.srcs/sources_1/bd/design_1/design_1_wrapper.v"
}
add_files -norecurse $wrapper_file
set_property top design_1_wrapper [get_filesets sources_1]
puts "wrapper added: $wrapper_file"

# ---------------- synthesis ----------------
puts " launching synthesis ..."
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set synth_progress [get_property PROGRESS [get_runs synth_1]]
puts "SYNTH PROGRESS: $synth_progress"
if {$synth_progress != "100%"} {
    puts "ERROR: synthesis failed"
    exit 1
}

# ---------------- implementation + bitstream ----------------
puts " launching implementation ..."
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
set impl_progress [get_property PROGRESS [get_runs impl_1]]
puts "IMPL PROGRESS: $impl_progress"
if {$impl_progress != "100%"} {
    puts "ERROR: implementation failed"
    exit 1
}

# ---------------- export XSA ----------------
write_hw_platform -fixed -include -force -file $proj_dir/$proj_name.xsa
file copy -force $proj_dir/$proj_name.runs/impl_1/$proj_name.bit $proj_dir/$proj_name.bit

puts "============================================================"
puts " BUILD OK"
puts "   bitstream : $proj_dir/$proj_name.bit"
puts "   XSA       : $proj_dir/$proj_name.xsa"
puts "============================================================"
exit 0
