# board.xdc - zynq_mini (xc7z010clg400-1) top-level pin constraints
#
# Rebuilt 2026-10-26: the original file was truncated to 0 bytes by a broken Tcl
# patch step.  Pin data comes from the authoritative board table
# (ZYNQ-mipi-Pi/板子IO分配.xlsx, bank34/bank35) and from the verified hdmi_ref
# design for the TMDS pairs.
#
# Bank34 note: the 34 EMIO bits land on bank34 lanes 8..24, which the board table
# marks NC (nothing attached), so they are free test pins.  Mapping used
# (lane/nibble order): gpio_emio[2k] = lane(8+k)_P, gpio_emio[2k+1] = lane(8+k)_N.

# ---------------------------------------------------------------- 50 MHz PL clock
set_property PACKAGE_PIN K17 [get_ports clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports clk_50m]
create_clock -period 20.000 -name clk_50m -waveform {0 10} [get_ports clk_50m]

# ---------------------------------------------------------------- HDMI TMDS
# R110..R117 = 39 ohm series termination, TMDS_33
set_property PACKAGE_PIN H16 [get_ports tmds_clk_p]
set_property PACKAGE_PIN H17 [get_ports tmds_clk_n]
set_property PACKAGE_PIN D19 [get_ports tmds_d0_p]
set_property PACKAGE_PIN D20 [get_ports tmds_d0_n]
set_property PACKAGE_PIN C20 [get_ports tmds_d1_p]
set_property PACKAGE_PIN B20 [get_ports tmds_d1_n]
set_property PACKAGE_PIN B19 [get_ports tmds_d2_p]
set_property PACKAGE_PIN A20 [get_ports tmds_d2_n]
set_property IOSTANDARD TMDS_33 [get_ports {tmds_clk_p tmds_clk_n tmds_d0_p tmds_d0_n tmds_d1_p tmds_d1_n tmds_d2_p tmds_d2_n}]
set_property SLEW FAST [get_ports {tmds_clk_p tmds_clk_n tmds_d0_p tmds_d0_n tmds_d1_p tmds_d1_n tmds_d2_p tmds_d2_n}]

# ---------------------------------------------------------------- HDMI +5V enable
# F17 -> TPS2051 (U13) EN, active high
set_property PACKAGE_PIN F17 [get_ports hdmi_5v_en]
set_property IOSTANDARD LVCMOS33 [get_ports hdmi_5v_en]

# ---------------------------------------------------------------- PL LEDs
set_property PACKAGE_PIN T12 [get_ports {led[0]}]
set_property PACKAGE_PIN U12 [get_ports {led[1]}]
set_property PACKAGE_PIN V12 [get_ports {led[2]}]
set_property PACKAGE_PIN W13 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

# ---------------------------------------------------------------- PL key (bank35)
set_property PACKAGE_PIN M19 [get_ports pl_key]
set_property IOSTANDARD LVCMOS33 [get_ports pl_key]

# ---------------------------------------------------------------- PL I2C to AT24C08
set_property PACKAGE_PIN G17 [get_ports eeprom_sda]
set_property PACKAGE_PIN G18 [get_ports eeprom_scl]
set_property IOSTANDARD LVCMOS33 [get_ports {eeprom_sda eeprom_scl}]
set_property PULLUP true [get_ports {eeprom_sda eeprom_scl}]

# ---------------------------------------------------------------- EMIO -> bank34 (NC)
set emio_pins {
     0 W14     1 Y14
     2 T16     3 U17
     4 V15     5 W15
     6 U14     7 U15
     8 U18     9 U19
    10 N18    11 P19
    12 N20    13 P20
    14 T20    15 U20
    16 V20    17 W20
    18 Y18    19 Y19
    20 V16    21 W16
    22 R16    23 R17
    24 T17    25 R18
    26 V17    27 V18
    28 W18    29 W19
    30 N17    31 P18
    32 P15    33 P16
}
# Written one line per bit: a foreach loop with a bracketed port name does not
# resolve through get_ports in an XDC, which left all 34 pins unconstrained.
set_property PACKAGE_PIN W14 [get_ports {gpio_emio[0]}]
set_property PACKAGE_PIN Y14 [get_ports {gpio_emio[1]}]
set_property PACKAGE_PIN T16 [get_ports {gpio_emio[2]}]
set_property PACKAGE_PIN U17 [get_ports {gpio_emio[3]}]
set_property PACKAGE_PIN V15 [get_ports {gpio_emio[4]}]
set_property PACKAGE_PIN W15 [get_ports {gpio_emio[5]}]
set_property PACKAGE_PIN U14 [get_ports {gpio_emio[6]}]
set_property PACKAGE_PIN U15 [get_ports {gpio_emio[7]}]
set_property PACKAGE_PIN U18 [get_ports {gpio_emio[8]}]
set_property PACKAGE_PIN U19 [get_ports {gpio_emio[9]}]
set_property PACKAGE_PIN N18 [get_ports {gpio_emio[10]}]
set_property PACKAGE_PIN P19 [get_ports {gpio_emio[11]}]
set_property PACKAGE_PIN N20 [get_ports {gpio_emio[12]}]
set_property PACKAGE_PIN P20 [get_ports {gpio_emio[13]}]
set_property PACKAGE_PIN T20 [get_ports {gpio_emio[14]}]
set_property PACKAGE_PIN U20 [get_ports {gpio_emio[15]}]
set_property PACKAGE_PIN V20 [get_ports {gpio_emio[16]}]
set_property PACKAGE_PIN W20 [get_ports {gpio_emio[17]}]
set_property PACKAGE_PIN Y18 [get_ports {gpio_emio[18]}]
set_property PACKAGE_PIN Y19 [get_ports {gpio_emio[19]}]
set_property PACKAGE_PIN V16 [get_ports {gpio_emio[20]}]
set_property PACKAGE_PIN W16 [get_ports {gpio_emio[21]}]
set_property PACKAGE_PIN R16 [get_ports {gpio_emio[22]}]
set_property PACKAGE_PIN R17 [get_ports {gpio_emio[23]}]
set_property PACKAGE_PIN T17 [get_ports {gpio_emio[24]}]
set_property PACKAGE_PIN R18 [get_ports {gpio_emio[25]}]
set_property PACKAGE_PIN V17 [get_ports {gpio_emio[26]}]
set_property PACKAGE_PIN V18 [get_ports {gpio_emio[27]}]
set_property PACKAGE_PIN W18 [get_ports {gpio_emio[28]}]
set_property PACKAGE_PIN W19 [get_ports {gpio_emio[29]}]
set_property PACKAGE_PIN N17 [get_ports {gpio_emio[30]}]
set_property PACKAGE_PIN P18 [get_ports {gpio_emio[31]}]
set_property PACKAGE_PIN P15 [get_ports {gpio_emio[32]}]
set_property PACKAGE_PIN P16 [get_ports {gpio_emio[33]}]
set_property IOSTANDARD LVCMOS33 [get_ports {gpio_emio[*]}]

# ---------------------------------------------------------------- clock domains
# The HDMI core runs from its own PLLE2 (pllclk0 = 368.75 MHz serial,
# pllclk1 = 73.75 MHz pixel).  The only thing crossing from the PS clock is the
# quasi-static pattern[3:0] control delivered by axi_gpio_1; pattern_gen_sel
# resynchronises it with two flops, so the crossing is genuinely asynchronous.
set_false_path -from [get_clocks clk_fpga_0] -to [get_clocks -regexp {pllclk[0-9]+}]
set_false_path -from [get_clocks -regexp {pllclk[0-9]+}] -to [get_clocks clk_fpga_0]

# Power-on reset comes from PS FCLK_RESET0_N and is stretched inside the pixel
# domain; recovery/removal against an unrelated clock is not a datapath.
set_false_path -from [get_cells -hierarchical -filter {NAME =~ *rst_cnt_reg*}]                -to   [get_cells -hierarchical -filter {NAME =~ *rst_sync_reg*}]
