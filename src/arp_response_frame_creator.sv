module arp_response_frame_creator
    import ethernet_frame_types_pkg::*;
    import ethernet_parameters_pkg::*;
(
    input logic rstn, clk,

    arp_if.consumer arp,

    ethernet_packet_if.producer ethernet_packet
);


typedef enum {
	IDLE,
	WAIT_FOR_ARP_REQUEST,
    GET_ARP_REQUEST_INFO,
	SEND_ARP_REPLY,
    FINALIZE_ARP_REPLY,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge clk or negedge rstn) begin
	if (!rstn) 	state <= IDLE;
	else		state <= next;
end

logic [7:0] packet_write;
logic [12:0] packet_occupancy;
logic packet_WrEn;

logic [15:0] packet_length_write;
logic packet_length_WrEn;

logic [7:0] byte_idx;

always_comb begin
	next = XXX;
	case(state)
		IDLE: begin	
			                                next = WAIT_FOR_ARP_REQUEST;
		end
		WAIT_FOR_ARP_REQUEST: begin
            if (arp.arp_reply_requested &&
                packet_occupancy < 4032)    next = GET_ARP_REQUEST_INFO;
            else                            next = WAIT_FOR_ARP_REQUEST;    //@ loopback
		end
        GET_ARP_REQUEST_INFO: begin
                                            next = SEND_ARP_REPLY;
        end
		SEND_ARP_REPLY: begin
            if (byte_idx == 8'd0)           next = FINALIZE_ARP_REPLY;
            else                            next = SEND_ARP_REPLY;          //@ loopback
		end
        FINALIZE_ARP_REPLY: begin
                                            next = IDLE;
        end
		default: next = XXX;
	endcase
end

ethernet_frame_arp_t ethernet_frame;

always_ff @(posedge clk or negedge rstn) begin
	if (!rstn) begin
        ethernet_frame <= '0;
        packet_write <= '0;
        packet_WrEn <= '0;
        packet_length_write <= '0;
        packet_length_WrEn <= '0;
        byte_idx <= 8'd59; // 60 byte packets (FCS handled by MAC)
	end else begin
		// Set all outputs to default.
        ethernet_frame.eth_hdr.dest_mac <= 48'hD8_BB_C1_CC_34_53;
        ethernet_frame.eth_hdr.src_mac <= SOURCE_MAC;
        ethernet_frame.eth_hdr.ethertype <= 16'h08_06;
        ethernet_frame.arp_packet.hardware_type <= 16'd1;
        ethernet_frame.arp_packet.protocol_type <= 16'h08_00;
        ethernet_frame.arp_packet.hardware_length <= 8'd6;
        ethernet_frame.arp_packet.protocol_length <= 8'd4;
        ethernet_frame.arp_packet.operation <= 16'd2;
        ethernet_frame.arp_packet.sender_hardware_address <= SOURCE_MAC;
        ethernet_frame.arp_packet.sender_protocol_address <= IPV4_ADDRESS;

        packet_write <= '0;
        packet_WrEn <= '0;
        packet_length_write <= '0;
        packet_length_WrEn <= '0;
		case(next)
			IDLE: begin
			end
			WAIT_FOR_ARP_REQUEST: begin
                ethernet_frame.arp_packet.target_hardware_address <= '0;
                ethernet_frame.arp_packet.target_protocol_address <= '0;
			end
            GET_ARP_REQUEST_INFO: begin
                ethernet_frame.arp_packet.target_hardware_address <= arp.sender_hardware_address;
                ethernet_frame.arp_packet.target_protocol_address <= arp.sender_protocol_address;
                byte_idx <= 8'd59;
            end
			SEND_ARP_REPLY: begin
                packet_write <= ethernet_frame[byte_idx*8 +: 8];
                packet_WrEn <= '1;
                byte_idx <= byte_idx - 8'd1;
			end
            FINALIZE_ARP_REPLY: begin
                packet_write <= ethernet_frame[byte_idx*8 +: 8];
                packet_WrEn <= '1;
                packet_length_write <= 16'd60;
                packet_length_WrEn <= '1;
            end
			default: begin
                ethernet_frame <= 'x;
                packet_write <= 'x;
                packet_WrEn <= 'x;
                packet_length_write <= 'x;
                packet_length_WrEn <= 'x;
                byte_idx <= 'x;
			end
		endcase
	end
end



logic [7:0] buffer_data_1;
logic [12:0] buffer_Rnum_1;
logic buffer_RdEn_1;
logic buffer_Empty_1;
//--------Copy here to design--------
	// Depth 4096, width 8, no output register, first-word-fall-through
	// Store packets.
	packet_buffer_fifo u_packet_buffer_fifo(
		.Reset(~rstn), //input Reset

		.Data(packet_write), //input [7:0] Data
		.Wnum(packet_occupancy), //output [12:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(packet_WrEn), //input WrEn


		.Q(buffer_data_1), //output [7:0] Q
		.Rnum(buffer_Rnum_1), //output [12:0] Rnum
		.RdClk(ethernet_packet.RdClk), //input RdClk
		.RdEn(buffer_RdEn_1), //input RdEn


		.Empty(buffer_Empty_1), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [15:0] buffer_data_2;
logic [7:0] buffer_Rnum_2;
logic buffer_RdEn_2;
logic buffer_Empty_2;
//--------Copy here to design--------
	// Depth 128, width 16, no output register, first-word-fall-through
	// Store length of each packet.
	packet_buffer_length_fifo u_packet_buffer_length_fifo(
		.Reset(~rstn), //input Reset

		.Data(packet_length_write), //input [15:0] Data
		.Wnum(), //output [3:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(packet_length_WrEn), //input WrEn


		.Q(buffer_data_2), //output [15:0] Q
		.Rnum(buffer_Rnum_2), //output [3:0] Rnum
		.RdClk(ethernet_packet.RdClk), //input RdClk
		.RdEn(buffer_RdEn_2), //input RdEn


		.Empty(buffer_Empty_2), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [5:0] skid_Wnum_1;
logic [5:0] skid_Wnum_1_reg;
logic skid_WrEn_1;
logic [1:0] delay_pipe_1;
assign buffer_RdEn_1 = (!buffer_Empty_1 & 
						skid_Wnum_1_reg < 6'd16);
assign skid_WrEn_1 = delay_pipe_1[1];	

always_ff @(posedge ethernet_packet.RdClk or negedge ethernet_packet.rstn_RdClk) begin
	if (!ethernet_packet.rstn_RdClk) begin
		delay_pipe_1 <= '0;
		skid_Wnum_1_reg <= '0;
	end else begin
		delay_pipe_1 <= {delay_pipe_1[0], buffer_RdEn_1};
		skid_Wnum_1_reg <= skid_Wnum_1;
	end
end

//--------Copy here to design--------
	// Depth 32, Width 8, No Output Register, First-Word-Fall-Through
	skid_fifo_sc_8bit u_skid_fifo_sc_packet(
		.Reset(~rstn), //input Reset
		.Clk(ethernet_packet.RdClk), //input Clk

		.Data(buffer_data_1), //input [7:0] Data
		.Wnum(skid_Wnum_1), //output [5:0] Wnum
		.WrEn(skid_WrEn_1), //input WrEn

		.Q(ethernet_packet.frame_data), //output [7:0] Q
		.RdEn(ethernet_packet.frame_RdEn), //input RdEn

		.Empty(), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [5:0] skid_Wnum_2;
logic [5:0] skid_Wnum_2_reg;
logic skid_WrEn_2;
logic [1:0] delay_pipe_2;
assign buffer_RdEn_2 = (!buffer_Empty_2 & 
						skid_Wnum_2_reg < 6'd16);
assign skid_WrEn_2 = delay_pipe_2[1];	

always_ff @(posedge ethernet_packet.RdClk or negedge ethernet_packet.rstn_RdClk) begin
	if (!ethernet_packet.rstn_RdClk) begin
		delay_pipe_2 <= '0;
		skid_Wnum_2_reg <= '0;
	end else begin
		delay_pipe_2 <= {delay_pipe_2[0], buffer_RdEn_2};
		skid_Wnum_2_reg <= skid_Wnum_2;
	end
end

//--------Copy here to design--------
	// Depth 32, Width 16, No Output Register, First-Word-Fall-Through
	skid_fifo_sc_16bit u_skid_fifo_sc_packet_length(
		.Reset(~rstn), //input Reset
		.Clk(ethernet_packet.RdClk), //input Clk

		.Data(buffer_data_2), //input [15:0] Data
		.Wnum(skid_Wnum_2), //output [5:0] Wnum
		.WrEn(skid_WrEn_2), //input WrEn

		.Q(ethernet_packet.frame_length), //output [15:0] Q
		.RdEn(ethernet_packet.frame_length_RdEn), //input RdEn

		.Empty(ethernet_packet.frame_length_Empty), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------


endmodule