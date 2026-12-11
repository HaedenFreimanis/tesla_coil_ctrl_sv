module tx_manager
(
    input logic clk,
	input logic rst,

	input   logic [7:0] s_axis_tdata,
    input   logic       s_axis_tvalid,
    input   logic       s_axis_tlast,
    output  logic       s_axis_tready,

    output	logic [7:0]	tx_mac_data,
	input 	logic 		tx_mac_clk,
    input   logic       tx_mac_ready,
	
	output 	logic 		tx_mac_valid,
	output 	logic		tx_mac_last
);


logic fifo_rden;
logic fifo_empty;
logic fifo_full;
assign s_axis_tready = !fifo_full;
logic [8:0] fifo_q;

logic [7:0] gray;
gray_counter #(
	.SIZE(8) // must exceed log2(max packets in FIFO): 4096 / 60 bytes ≈ 68 
) u_gray_counter (
	.clk(clk),
	.rst(rst),
	.full('0),
	.inc(s_axis_tvalid && s_axis_tready && s_axis_tlast),

	.gray(gray)
);


//--------Copy here to design--------
	// Depth 4096, width 9, Output Register, Standard FIFO
	// Store packets.
	packet_buffer_fifo u_packet_buffer_fifo(
		.Reset(rst), //input Reset

		.Data({s_axis_tlast, s_axis_tdata}), //input [8:0] Data
		.Wnum(), //output [12:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(s_axis_tvalid && s_axis_tready), //input WrEn


		.Q(fifo_q), //output [8:0] Q
		.Rnum(), //output [12:0] Rnum
		.RdClk(tx_mac_clk), //input RdClk
		.RdEn(fifo_rden), //input RdEn


		.Empty(fifo_empty), //output Empty
		.Full(fifo_full) //output Full
	);
//--------Copy end-------------------

logic tx_mac_clk_rst;
reset_sync u_reset_sync (
	.arst(rst),
	.clk (tx_mac_clk),
	.rst (tx_mac_clk_rst)
);

// Packet count into tx_mac_clk: Gray code through two flops, then binary.
logic [7:0] gray_s1, gray_s2;
always_ff @(posedge tx_mac_clk) begin
	if (tx_mac_clk_rst)	{gray_s2, gray_s1} <= '0;
	else				{gray_s2, gray_s1} <= {gray_s1, gray};
end

logic [7:0] tx_mac_clk_availible_packets_cnt;
gray_to_bin #(
	.SIZE(8)
) u_gray_to_bin (
	.gray(gray_s2),
	.bin(tx_mac_clk_availible_packets_cnt)
);

logic tx_mac_clk_last;
fifo_reg_to_fwft #(
	.W(9),
	.LAT(2)
) packet_in (
	.clk(tx_mac_clk),
	.rst(tx_mac_clk_rst),

	.fifo_rden(fifo_rden),
	.fifo_empty(fifo_empty),
	.fifo_q(fifo_q),

	.dout({tx_mac_clk_last, tx_mac_data}),
	.empty(),
	.rd_en(tx_mac_valid && tx_mac_ready)	// pop only bytes the MAC takes
);





typedef enum  {
	IDLE,
	WAIT_FOR_PACKET,
	SENDING_PACKET,
	FINISHED_PACKET,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge tx_mac_clk) begin
	if (tx_mac_clk_rst)	state <= IDLE;
	else				state <= next;
end

logic [7:0] completed_packets_cnt;
wire packet_available = (tx_mac_clk_availible_packets_cnt != completed_packets_cnt);

always_comb begin
	next = XXX;
	case(state)
		IDLE: begin
									next = WAIT_FOR_PACKET;
		end
		WAIT_FOR_PACKET: begin
			if (packet_available) 	next = SENDING_PACKET;
			else 					next = WAIT_FOR_PACKET;		//@ loopback
		end
		SENDING_PACKET: begin
			if (tx_mac_ready && tx_mac_clk_last) 	next = FINISHED_PACKET;
			else					next = SENDING_PACKET; 		//@ loopback
		end
		FINISHED_PACKET: begin
									next = IDLE;
		end
		default: next = XXX;
	endcase
end

// The last byte is flagged while it is on tx_mac_data, not a cycle later.
assign tx_mac_last = tx_mac_valid && tx_mac_clk_last;

always_ff @(posedge tx_mac_clk) begin
	if (tx_mac_clk_rst) begin
		tx_mac_valid 			<= '0;
		completed_packets_cnt 	<= '0;
	end else begin
		tx_mac_valid 	<= '0;
		case(next)
			IDLE: begin
			end
			WAIT_FOR_PACKET: begin
			end
			SENDING_PACKET: begin
				tx_mac_valid 	<= '1;
			end
			FINISHED_PACKET: begin
				completed_packets_cnt <= completed_packets_cnt + 8'd1;
			end
			default: begin
				tx_mac_valid 				<= 'x;
			end
		endcase
	end
end

endmodule
