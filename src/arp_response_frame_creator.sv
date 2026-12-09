module arp_response_frame_creator
    import ethernet_frame_types_pkg::*;
    import ethernet_parameters_pkg::*;
(
    input logic rstn, clk,

    arp_if.consumer arp,

    ethernet_packet_if.producer ethernet_packet
);


arp_if arp_sync();
assign arp_sync.clk 				= clk;
assign arp_sync.rstn 				= rstn;
assign arp_sync.arp_reply_requested = '0;

logic arp_cdc_empty;
logic arp_cdc_RdEn;
//--------Copy here to design--------
	// Width 80, Depth 2, Output Register, First-Word-Fall-Through
	cdc_fifo_80bit your_instance_name(
		.Reset(~rstn), //input Reset

		.Data({arp.sender_hardware_address, arp.sender_protocol_address}), //input [79:0] Data
		.WrClk(arp.clk), //input WrClk
		.WrEn(arp.arp_reply_requested), //input WrEn

		.Q({arp_sync.sender_hardware_address, arp_sync.sender_protocol_address}), //output [79:0] Q
		.RdClk(clk), //input RdClk
		.RdEn(arp_cdc_RdEn), //input RdEn

		.Empty(arp_cdc_empty), //output Empty
		.Full() //output Full
	);

//--------Copy end-------------------

typedef enum {
	IDLE,
	WAIT_FOR_ARP_REQUEST,
    GET_ARP_REQUEST_INFO,
	WAIT_FOR_ARP_VALID,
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
            if (!arp_cdc_empty 	&&
                packet_occupancy < 4032)    next = GET_ARP_REQUEST_INFO;
            else                            next = WAIT_FOR_ARP_REQUEST;    //@ loopback
		end
        GET_ARP_REQUEST_INFO: begin
                                            next = WAIT_FOR_ARP_VALID;
        end
		WAIT_FOR_ARP_VALID: begin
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
		arp_cdc_RdEn <= '0;

        ethernet_frame <= '0;
        packet_write <= '0;
        packet_WrEn <= '0;
        packet_length_write <= '0;
        packet_length_WrEn <= '0;
        byte_idx <= 8'd59; // 60 byte packets (FCS handled by MAC)
	end else begin
		arp_cdc_RdEn <= '0;

        // dest_mac is not set here: it is the requester's MAC, latched in WAIT_FOR_ARP_VALID.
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
                ethernet_frame.eth_hdr.dest_mac <= '0;
                ethernet_frame.arp_packet.target_hardware_address <= '0;
                ethernet_frame.arp_packet.target_protocol_address <= '0;
			end
            GET_ARP_REQUEST_INFO: begin
				arp_cdc_RdEn <= '1;
            end
			WAIT_FOR_ARP_VALID: begin
                ethernet_frame.eth_hdr.dest_mac <= arp_sync.sender_hardware_address;
				ethernet_frame.arp_packet.target_hardware_address <= arp_sync.sender_hardware_address;
                ethernet_frame.arp_packet.target_protocol_address <= arp_sync.sender_protocol_address;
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



//--------Copy here to design--------
	// Depth 4096, Width 8, Output Register, Standard FIFO
	// Store packets.
	packet_buffer_fifo u_packet_buffer_fifo(
		.Reset(~rstn), //input Reset

		.Data(packet_write), //input [7:0] Data
		.Wnum(packet_occupancy), //output [12:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(packet_WrEn), //input WrEn


		.Q(ethernet_packet.frame_data), //output [7:0] Q
		.Rnum(), //output [12:0] Rnum
		.RdClk(ethernet_packet.RdClk), //input RdClk
		.RdEn(ethernet_packet.frame_RdEn), //input RdEn


		.Empty(), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

//--------Copy here to design--------
	// Depth 128, Width 16, Output Register, Standard FIFO
	// Store length of each packet.
	packet_buffer_length_fifo u_packet_buffer_length_fifo(
		.Reset(~rstn), //input Reset

		.Data(packet_length_write), //input [15:0] Data
		.Wnum(), //output [3:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(packet_length_WrEn), //input WrEn


		.Q(ethernet_packet.frame_length), //output [15:0] Q
		.Rnum(), //output [3:0] Rnum
		.RdClk(ethernet_packet.RdClk), //input RdClk
		.RdEn(ethernet_packet.frame_length_RdEn), //input RdEn


		.Empty(ethernet_packet.frame_length_Empty), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

endmodule