//Copyright (C)2014-2026 Gowin Semiconductor Corporation.
//All rights reserved.
//File Title: Template file for instantiation
//Tool Version: V1.9.12.04 (64-bit)(89079)
//IP Version: 1.1
//Device: GW5AST-138
//Device Version: B
//Part Number: GW5AST-LV138PG484AC1/I0
//Device-Package: GW5AST-138B-PBGA484A
//Created Time: Wed Dec  9 18:32:46 2026

//Change the instance name and port connections to the signal names
//--------Copy here to design--------

	packet_buffer_fifo your_instance_name(
		.Data(Data), //input [8:0] Data
		.Reset(Reset), //input Reset
		.WrClk(WrClk), //input WrClk
		.RdClk(RdClk), //input RdClk
		.WrEn(WrEn), //input WrEn
		.RdEn(RdEn), //input RdEn
		.Wnum(Wnum), //output [12:0] Wnum
		.Rnum(Rnum), //output [12:0] Rnum
		.Q(Q), //output [8:0] Q
		.Empty(Empty), //output Empty
		.Full(Full) //output Full
	);

//--------Copy end-------------------
