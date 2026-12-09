// PCB timing constraints (top_pcb). For the dock use timing.sdc instead; enable exactly one.
// Same as timing.sdc plus the ADC3908S025 data clock (25 MS/s).
create_clock -name main_clock_raw -period 20 -waveform {0 10} [get_ports {clk_50m}]
create_clock -name adc_dclk -period 40 -waveform {0 20} [get_ports {adc_dclk}]
create_clock -name RGMII_RXC -period 8 -waveform {0 4} [get_ports {RGMII_RXC}]
create_generated_clock -name main_clock -source [get_ports {clk_50m}] -master_clock main_clock_raw -divide_by 1 [get_pins {u_core/u_PLL_main/u_pll/PLL_inst/CLKOUT0}]
create_generated_clock -name PHY_CLK -source [get_ports {clk_50m}] -master_clock main_clock_raw -divide_by 2 [get_pins {u_core/u_PLL_main/u_pll/PLL_inst/CLKOUT1}]
create_generated_clock -name gtx_clk -source [get_ports {clk_50m}] -master_clock main_clock_raw -divide_by 2 -multiply_by 5 [get_pins {u_core/u_PLL_main/u_pll/PLL_inst/CLKOUT2}]
create_generated_clock -name packet_consolidation_clk -source [get_ports {clk_50m}] -master_clock main_clock_raw -divide_by 2 -multiply_by 5 [get_pins {u_core/u_PLL_main/u_pll/PLL_inst/CLKOUT3}]
set_clock_groups -asynchronous -group [get_clocks {main_clock_raw}] -group [get_clocks {RGMII_RXC}] -group [get_clocks {adc_dclk}] -group [get_clocks {main_clock}] -group [get_clocks {PHY_CLK}] -group [get_clocks {gtx_clk}] -group [get_clocks {packet_consolidation_clk}]
