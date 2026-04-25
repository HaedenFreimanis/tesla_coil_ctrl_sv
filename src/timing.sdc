//Copyright (C)2014-2026 GOWIN Semiconductor Corporation.
//All rights reserved.
//File Title: Timing Constraints file
//Tool Version: V1.9.12 (64-bit) 
//Created Time: 2026-01-25 17:16:48
create_clock -name clk50m -period 20 -waveform {0 10} [get_ports {clk_50MHz}]
create_clock -name rgmii_rxc -period 8 -waveform {0 4} [get_ports {RGMII_RXC}]
create_generated_clock -name AE350_DDR_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 1 -multiply_by 1 -duty_cycle 50 [get_pins {u_Gowin_PLL_AE350/u_pll/PLL_inst/CLKOUT0}]
create_generated_clock -name AE350_CORE_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 1 -multiply_by 1 -duty_cycle 50 [get_pins {u_Gowin_PLL_AE350/u_pll/PLL_inst/CLKOUT1}]
create_generated_clock -name AE350_AHB_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 1 -multiply_by 1 -duty_cycle 50 [get_pins {u_Gowin_PLL_AE350/u_pll/PLL_inst/CLKOUT2}]
create_generated_clock -name AE350_APB_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 1 -multiply_by 1 -duty_cycle 50 [get_pins {u_Gowin_PLL_AE350/u_pll/PLL_inst/CLKOUT3}]
create_generated_clock -name AE350_RTC_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 5 -multiply_by 1 -duty_cycle 50 [get_pins {u_Gowin_PLL_AE350/u_pll/PLL_inst/CLKOUT4}]
create_generated_clock -name GTX_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 2 -multiply_by 5 -duty_cycle 50 [get_pins {u_Gowin_PLL_Eth/u_pll/PLL_inst/CLKOUT0}]
create_generated_clock -name PHY_CLK -source [get_ports {clk_50MHz}] -master_clock clk50m -divide_by 2 -multiply_by 1 -duty_cycle 50 [get_pins {u_Gowin_PLL_Eth/u_pll/PLL_inst/CLKOUT1}]
set_clock_groups -asynchronous -group [get_clocks {clk50m AE350_DDR_CLK AE350_CORE_CLK AE350_AHB_CLK AE350_APB_CLK AE350_RTC_CLK GTX_CLK PHY_CLK}] -group [get_clocks {rgmii_rxc}]