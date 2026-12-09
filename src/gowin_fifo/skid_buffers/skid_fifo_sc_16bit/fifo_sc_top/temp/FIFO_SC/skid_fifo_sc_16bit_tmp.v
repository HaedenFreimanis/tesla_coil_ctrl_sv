//Copyright (C)2014-2026 Gowin Semiconductor Corporation.
//All rights reserved.
//File Title: Template file for instantiation
//Tool Version: V1.9.12.04 (64-bit)(89079)
//IP Version: 1.1
//Device: GW5AST-138
//Device Version: B
//Part Number: GW5AST-LV138PG484AC1/I0
//Device-Package: GW5AST-138B-PBGA484A
//Created Time: Tue Dec  8 17:08:35 2026

//Change the instance name and port connections to the signal names
//--------Copy here to design--------

	skid_fifo_sc_16bit your_instance_name(
		.Data(Data), //input [15:0] Data
		.Clk(Clk), //input Clk
		.WrEn(WrEn), //input WrEn
		.RdEn(RdEn), //input RdEn
		.Reset(Reset), //input Reset
		.Wnum(Wnum), //output [5:0] Wnum
		.Q(Q), //output [15:0] Q
		.Empty(Empty), //output Empty
		.Full(Full) //output Full
	);

//--------Copy end-------------------
