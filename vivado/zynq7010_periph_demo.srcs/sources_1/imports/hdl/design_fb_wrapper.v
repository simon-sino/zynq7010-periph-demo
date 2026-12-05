//Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
//Copyright 2022-2026 Advanced Micro Devices, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2026.1 (win64) Build 6511674 Tue Jun 16 11:02:23 MDT 2026
//Date        : Sun Oct 25 18:56:34 2026
//Host        : NotYourWin running 64-bit major release  (build 9200)
//Command     : generate_target design_fb_wrapper.bd
//Design      : design_fb_wrapper
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module design_fb_wrapper
   (clk50_0,
    clk_n_0,
    clk_p_0,
    data_n_0,
    data_p_0,
    hdmi_5v_en_0);
  input clk50_0;
  output clk_n_0;
  output clk_p_0;
  output [2:0]data_n_0;
  output [2:0]data_p_0;
  output hdmi_5v_en_0;

  wire clk50_0;
  wire clk_n_0;
  wire clk_p_0;
  wire [2:0]data_n_0;
  wire [2:0]data_p_0;
  wire hdmi_5v_en_0;

  design_fb design_fb_i
       (.clk50_0(clk50_0),
        .clk_n_0(clk_n_0),
        .clk_p_0(clk_p_0),
        .data_n_0(data_n_0),
        .data_p_0(data_p_0),
        .hdmi_5v_en_0(hdmi_5v_en_0));
endmodule
