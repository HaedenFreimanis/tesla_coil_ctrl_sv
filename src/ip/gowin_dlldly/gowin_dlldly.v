//Copyright (C)2014-2025 Gowin Semiconductor Corporation.
//All rights reserved.
//File Title: IP file
//Tool Version: V1.9.12 (64-bit)
//Part Number: GW5AST-LV138PG484AC1/I0
//Device: GW5AST-138
//Device Version: B
//Created Time: Sun Jan 25 12:29:05 2026

module Gowin_DLLDLY (clkout, clkin);

output clkout;
input clkin;

wire flag_o;
wire gw_gnd;

assign gw_gnd = 1'b0;

DLLDLY dllDly_inst (
    .CLKOUT(clkout),
    .FLAG(flag_o),
    .CLKIN(clkin),
    .DLLSTEP({gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd}),
    .LOADN(gw_gnd),
    .MOVE(gw_gnd),
    .CSTEP({gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd})
);

defparam dllDly_inst.DLY_SIGN = 1'b0;
defparam dllDly_inst.DLY_ADJ = 159;
defparam dllDly_inst.DYN_DLY_EN = "FALSE";
defparam dllDly_inst.ADAPT_EN = "FALSE";
defparam dllDly_inst.STEP_SEL = 1'b0;

endmodule //Gowin_DLLDLY
