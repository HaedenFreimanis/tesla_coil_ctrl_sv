//Copyright (C)2014-2026 GOWIN Semiconductor Corporation.
//All rights reserved.
//File Title: Timing Constraints file
//Tool Version: V1.9.12 (64-bit) 
//Created Time: 2026-04-25 14:33:06
create_clock -name clk50m -period 20 -waveform {0 10} [get_ports {clk_50m}]
create_clock -name rgmii_rxc -period 8 -waveform {0 4} [get_ports {RGMII_RXC}]
create_clock -name adc_dclk -period 40 -waveform {0 20} [get_ports {adc_dclk}]
create_generated_clock -name GTX_CLK -source [get_ports {clk_50m}] -master_clock clk50m -divide_by 2 -multiply_by 5 -duty_cycle 50 [get_pins {u_ethernet_io/u_Gowin_PLL_Eth/u_pll/PLL_inst/CLKOUT0}]
//create_generated_clock -name rgmii_txc -source [get_pins {u_ethernet_io/u_Gowin_PLL_Eth/u_pll/PLL_inst/CLKOUT0}] -master_clock GTX_CLK -offset 2 [get_pins {u_ethernet_io/RGMII_TXC_DLLDLY/dllDly_inst/CLKOUT}]
//set_clock_groups -asynchronous -group [get_clocks {clk50m}] -group [get_clocks {GTX_CLK rgmii_txc}] -group [get_clocks {rgmii_rxc}] -group [get_clocks {adc_dclk}]
