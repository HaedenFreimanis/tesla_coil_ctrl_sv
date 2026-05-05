module ethernet_io_FSM
(
	input logic rstn,

	output	logic [7:0]		tx_mac_data,
	input 	logic 			tx_mac_clk,
    input   logic           tx_mac_ready,
	
	output 	logic 			tx_mac_valid,
	output 	logic			tx_mac_last,

	// Doing this instead of a parameterized array because system verilog cannot unroll a for loop with interface_array[i].
	// Could still keep it an array and manually write out array[0], array[1], ... but I do this so I remember I need to modify this when changing amount of consumer.
	// To add more consumers, modify the first always_comb block, and the MUX_PACKET case in always_ff block
	// 0 is highest priority
	ethernet_packet_if.consumer ethernet_packet_0,
	ethernet_packet_if.consumer ethernet_packet_1
);

logic rstn_tx_mac_clk_domain;
Reset_Bridge u_Reset_Bridge_ethTx (
	.external_rstn(rstn),
	.clock        (tx_mac_clk),
	.internal_rstn(rstn_tx_mac_clk_domain)
);

logic [15:0] selected_packet;

logic frame_length_Empty;
logic length_buffer_RdEn;
logic [15:0] packet_length;

always_comb begin
	frame_length_Empty = '1;
	if (!ethernet_packet_0.frame_length_Empty) begin
		frame_length_Empty = '0;
	end
	if (!ethernet_packet_1.frame_length_Empty) begin
		frame_length_Empty = '0;
	end


	ethernet_packet_0.frame_RdClk 			= tx_mac_clk;
	ethernet_packet_0.frame_length_RdClk 	= tx_mac_clk;
	ethernet_packet_1.frame_RdClk 			= tx_mac_clk;
	ethernet_packet_1.frame_length_RdClk 	= tx_mac_clk;

	tx_mac_data 	= '0;
	packet_length 	= '0;
	if(selected_packet == 16'd1) begin
		tx_mac_data 	= ethernet_packet_1.frame_data;
		packet_length 	= ethernet_packet_1.frame_length;
		ethernet_packet_1.frame_RdEn 		= tx_mac_ready;
		ethernet_packet_1.frame_length_RdEn = length_buffer_RdEn;
	end else begin
		ethernet_packet_1.frame_RdEn 		= '0;
		ethernet_packet_1.frame_length_RdEn = '0;
	end
	if(selected_packet == 16'd0) begin
		tx_mac_data 	= ethernet_packet_0.frame_data;
		packet_length 	= ethernet_packet_0.frame_length;
		ethernet_packet_0.frame_RdEn 		= tx_mac_ready;
		ethernet_packet_0.frame_length_RdEn = length_buffer_RdEn;
	end else begin
		ethernet_packet_0.frame_RdEn 		= '0;
		ethernet_packet_0.frame_length_RdEn = '0;
	end
end



typedef enum  {
	IDLE,
	WAIT_FOR_PACKET,
	MUX_PACKET,
	PREPARE_TO_SEND,
	WAIT_FOR_TX_READY,
	SENDING_PACKET,
	FINALIZE_PACKET,
	FINISHED_PACKET,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge tx_mac_clk or negedge rstn_tx_mac_clk_domain) begin
	if (!rstn_tx_mac_clk_domain)	state <= IDLE;
	else							state <= next;
end

logic [15:0] bytes_to_send;

always_comb begin
	next = XXX;	// Should this be 'x?
	case(state)
		IDLE: begin
										next = WAIT_FOR_PACKET;
		end
		WAIT_FOR_PACKET: begin
			if (!frame_length_Empty) 	next = MUX_PACKET;
			else 						next = WAIT_FOR_PACKET;		//@ loopback
		end
		MUX_PACKET: begin
										next = PREPARE_TO_SEND;
		end	
		PREPARE_TO_SEND: begin
										next = WAIT_FOR_TX_READY;
		end
		WAIT_FOR_TX_READY: begin
			if (tx_mac_ready)			next = SENDING_PACKET;
			else						next = WAIT_FOR_TX_READY;	//@ loopback
		end
		SENDING_PACKET: begin
			if (bytes_to_send == 16'd2) next = FINALIZE_PACKET;
			else						next = SENDING_PACKET; 		//@ loopback
		end
		FINALIZE_PACKET: begin
										next = FINISHED_PACKET;
		end
		FINISHED_PACKET: begin
										next = IDLE;
		end
		default: next = XXX;
	endcase
end

always_ff @(posedge tx_mac_clk or negedge rstn_tx_mac_clk_domain) begin
	if (!rstn_tx_mac_clk_domain) begin
		// Set outputs to default
		selected_packet <= '0;

		tx_mac_valid <= '0;
		tx_mac_last <= '0;
		bytes_to_send <= '0;
		length_buffer_RdEn <= '0;
	end else begin
		// Set all outputs to default here as well.
		tx_mac_valid <= '0;
		tx_mac_last <= '0;
		bytes_to_send <= bytes_to_send;
		length_buffer_RdEn <= '0;
		case(next)
			IDLE: begin
				selected_packet <= '0;
			end
			WAIT_FOR_PACKET: begin
			end
			MUX_PACKET: begin
				// Highest priority packet is the last if statement.
				if (!ethernet_packet_1.frame_length_Empty) begin
						selected_packet <= 16'd1;
				end
				if (!ethernet_packet_0.frame_length_Empty) begin
						selected_packet <= 16'd0;
				end

			end
			PREPARE_TO_SEND: begin
				bytes_to_send <= packet_length;
				length_buffer_RdEn <= '1;
			end
			WAIT_FOR_TX_READY: begin
				tx_mac_valid <= '1;
			end
			SENDING_PACKET: begin
				tx_mac_valid <= '1;
				bytes_to_send <= bytes_to_send - 16'd1;
			end
			FINALIZE_PACKET: begin
				tx_mac_valid <= '1;
				tx_mac_last <= '1;
			end
			FINISHED_PACKET: begin
			end
			default: {selected_packet, tx_mac_valid, tx_mac_last, bytes_to_send, length_buffer_RdEn} <= 'x; // Put {outputs} <= 'x;
		endcase
	end
end




endmodule