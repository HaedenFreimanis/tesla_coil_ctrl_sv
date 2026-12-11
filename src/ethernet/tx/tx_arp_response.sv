module tx_arp_response
    import ethernet_frame_types_pkg::*;
    import ethernet_parameters_pkg::*;
(
    input   logic clk,
    input   logic rst,

    input   logic [79:0] arp_event_data,    // {Sender Hardware Address 48 bit, Sender Protocol Address 32 bit}
    input   logic        arp_event_fifo_empty,
    output  logic        arp_event_fifo_rd_en,

    output  logic [7:0] m_axis_tdata,
    output  logic       m_axis_tvalid,
    output  logic       m_axis_tlast,
    input   logic       m_axis_tready
);



typedef enum {
	IDLE,
	WAIT_FOR_ARP_REQUEST,
    CREATE_ARP_RESPONSE,
	SEND_DATA,
	SEND_LAST,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge clk) begin
	if (rst) 	state <= IDLE;
	else		state <= next;
end


logic [15:0] data_idx;
wire transfer = m_axis_tvalid && m_axis_tready;

always_comb begin
	next = XXX;
	case(state)
		IDLE: begin	
			                                next = WAIT_FOR_ARP_REQUEST;
		end
		WAIT_FOR_ARP_REQUEST: begin
            if (!arp_event_fifo_empty)      next = CREATE_ARP_RESPONSE;
        else                                next = WAIT_FOR_ARP_REQUEST;    //@ loopback
		end
        CREATE_ARP_RESPONSE: begin
                                            next = SEND_DATA;
        end
		SEND_DATA: begin
            if (transfer && data_idx == 1)  next = SEND_LAST;
            else                            next = SEND_DATA;               //@ loopback   
        end
        SEND_LAST: begin
            if (transfer)                   next = IDLE;
            else                            next = SEND_LAST;               //@ loopback
        end
		default: next = XXX;
	endcase
end

always_ff @(posedge clk) begin
    if (rst)                                    data_idx <= 16'd59;
    else if (state == IDLE)                     data_idx <= 16'd59;
    else if (state == SEND_DATA && transfer)    data_idx <= data_idx - 1'b1;
end

ethernet_frame_arp_t arp_response_frame;

assign m_axis_tdata = arp_response_frame[data_idx*8 +: 8];

always_ff @(posedge clk) begin
	if (rst) begin
        arp_response_frame <= '0;
        arp_response_frame.eth_hdr.src_mac <= SOURCE_MAC;
        arp_response_frame.eth_hdr.ethertype <= 16'h08_06;
        arp_response_frame.arp_packet.hardware_type <= 16'd1;
        arp_response_frame.arp_packet.protocol_type <= 16'h08_00;
        arp_response_frame.arp_packet.hardware_length <= 8'd6;
        arp_response_frame.arp_packet.protocol_length <= 8'd4;
        arp_response_frame.arp_packet.operation <= 16'd2;
        arp_response_frame.arp_packet.sender_hardware_address <= SOURCE_MAC;
        arp_response_frame.arp_packet.sender_protocol_address <= IPV4_ADDRESS;

        arp_event_fifo_rd_en <= '0;

        m_axis_tvalid   <= 0;
        m_axis_tlast    <= 0;
	end else begin
        arp_event_fifo_rd_en <= '0;

        m_axis_tvalid   <= 0;
        m_axis_tlast    <= 0;
		case(next)
			IDLE: begin
			end
			WAIT_FOR_ARP_REQUEST: begin
			end
			CREATE_ARP_RESPONSE: begin
                arp_response_frame.eth_hdr.dest_mac                     <= arp_event_data[79:32];
				arp_response_frame.arp_packet.target_hardware_address   <= arp_event_data[79:32];
                arp_response_frame.arp_packet.target_protocol_address   <= arp_event_data[31:0];

                arp_event_fifo_rd_en <= '1;
			end
			SEND_DATA: begin
                m_axis_tvalid <= 1;
			end
            SEND_LAST: begin
                m_axis_tvalid   <= 1;
                m_axis_tlast    <= 1;
            end
			default: begin
                arp_event_fifo_rd_en <= 'x;

                m_axis_tvalid   <= 'x;
                m_axis_tlast    <= 'x;
			end
		endcase
	end
end

endmodule
