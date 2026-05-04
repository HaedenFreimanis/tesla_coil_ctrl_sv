module arp_response_frame_creator
    import ethernet_frame_types_pkg::*;
    import ethernet_parameters_pkg::*;
(
    input logic clk_50m, rstn,



    output logic [7:0] frame_data,
    input logic frame_RdClk,
    input logic frame_RdEn,

	output logic [15:0] frame_length,
	input logic frame_length_RdClk,
	input logic frame_length_RdEn,
	output logic no_frames
);



endmodule