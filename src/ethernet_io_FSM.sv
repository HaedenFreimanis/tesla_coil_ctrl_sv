module ethernet_io_FSM(
    output  logic           length_buffer_RdEn, tx_mac_valid, tx_mac_last,
    input   logic           packets_none, 
    input   logic [15:0]    packet_length, 
    input   logic           tx_mac_ready, tx_mac_clk, rstn
);

logic rstn_tx_mac_clk_domain;
Reset_Bridge u_Reset_Bridge_ethTx (
	.external_rstn(rstn),
	.clock        (tx_mac_clk),
	.internal_rstn(rstn_tx_mac_clk_domain)
);



typedef enum  {
	IDLE,
	WAIT_FOR_PACKET,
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
			if (!packets_none) 			next = PREPARE_TO_SEND;
			else 						next = WAIT_FOR_PACKET;		//@ loopback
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
			end
			WAIT_FOR_PACKET: begin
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
			default: {tx_mac_valid, tx_mac_last, bytes_to_send, length_buffer_RdEn} <= 'x; // Put {outputs} <= 'x;

		endcase
	end
end




endmodule