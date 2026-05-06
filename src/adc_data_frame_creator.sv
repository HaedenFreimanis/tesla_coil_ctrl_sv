module adc_data_frame_creator
    import ethernet_frame_types_pkg::*;
	import ethernet_parameters_pkg::*;
(
    input logic rstn, clk,
    input logic adc_dclk,
    input logic [7:0] adc_d,

	ethernet_packet_if.producer ethernet_packet
);

// logic [12:0] num_adc_sample;
// logic [7:0] adc_sample;
// logic adc_sample_RdEn;
// //--------Copy here to design--------
// 	// Depth 4096, width 8, no output register, first-word-fall-through
// 	adc_fifo u_adc_fifo(
// 		.Reset(~rstn), //input Reset

// 		.Data(adc_d), //input [7:0] Data
// 		.WrClk(adc_dclk), //input WrClk
// 		.WrEn(1'b1), //input WrEn

// 		.Q(adc_sample), //output [7:0] Q
// 		.RdClk(clk), //input RdClk
// 		.RdEn(adc_sample_RdEn), //input RdEn
// 		.Rnum(num_adc_sample), //output [12:0] Rnum
		
// 		.Empty(), //output Empty
// 		.Full() //output Full
// 	);
// //--------Copy end-------------------

// TANG 138k version.
logic [7:0] counter;
always_ff @(posedge clk) begin
	counter <= counter + 8'd1;
end

logic [12:0] num_adc_sample;
logic [7:0] adc_sample;
logic adc_sample_RdEn;
//--------Copy here to design--------
	// Depth 4096, width 8, no output register, first-word-fall-through
	adc_fifo u_adc_fifo(
		.Reset(~rstn), //input Reset

		.Data(counter), //input [7:0] Data
		.WrClk(clk), //input WrClk
		.WrEn(counter[1]), //input WrEn

		.Q(adc_sample), //output [7:0] Q
		.RdClk(clk), //input RdClk
		.RdEn(adc_sample_RdEn), //input RdEn
		.Rnum(num_adc_sample), //output [12:0] Rnum
		
		.Empty(), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------







typedef enum {
	IDLE,
	WAIT_FOR_DATA,
	IPV4_CHECKSUM_S1,
	IPV4_CHECKSUM_S2,
	IPV4_CHECKSUM_S3,
	IPV4_CHECKSUM_S4,
	IPV4_CHECKSUM_S5,
	IPV4_CHECKSUM_S6,
	SEND_HDR,
	SEND_TRANSITION,
	SEND_DATA,
	SEND_DATA_END,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge clk or negedge rstn) begin
	if (!rstn) 	state <= IDLE;
	else		state <= next;
end

logic [12:0] adc_pB_occupancy;
logic adc_pB_WrEn;

logic [15:0] hdr_idx; // Byte of header being sent
logic [15:0] data_idx; // Bytes of data sent.
logic [7:0] adc_pB_data_write;
logic [15:0] packet_length_write;
logic packet_length_WrEn;

always_comb begin
	next = XXX;
	case(state)
		IDLE: begin	
											next = WAIT_FOR_DATA;
		end
		WAIT_FOR_DATA: begin
			if (num_adc_sample > 1238 && // 1280-42 = 1238, where 42 is the total header size (14+20+8)
				adc_pB_occupancy < 2048)	next = IPV4_CHECKSUM_S1;
			else							next = WAIT_FOR_DATA;			//@ loopback
		end
		IPV4_CHECKSUM_S1: 					next = IPV4_CHECKSUM_S2;
		IPV4_CHECKSUM_S2: 					next = IPV4_CHECKSUM_S3;
		IPV4_CHECKSUM_S3: 					next = IPV4_CHECKSUM_S4;
		IPV4_CHECKSUM_S4: 					next = IPV4_CHECKSUM_S5;
		IPV4_CHECKSUM_S5: 					next = IPV4_CHECKSUM_S6;
		IPV4_CHECKSUM_S6: 					next = SEND_HDR;
		SEND_HDR: begin
			if (hdr_idx == 0)				next = SEND_TRANSITION;
			else							next = SEND_HDR;				//@ loopback
		end
		SEND_TRANSITION: begin
											next = SEND_DATA;
		end
		SEND_DATA: begin
			if (data_idx == 1238)			next = SEND_DATA_END;
			else							next = SEND_DATA;				//@ loopback
		end
		SEND_DATA_END: begin
											next = IDLE;
		end
		default: next = XXX;
	endcase
end

logic [19:0] stage1_sum [0:4];
logic [19:0] stage2_sum [0:2];
logic [19:0] stage3_sum [0:1];
logic [19:0] stage4_sum;
logic [16:0] folded_sum;

eth_hdr_t eth_hdr;
ipv4_hdr_t ipv4_hdr;
udp_hdr_t udp_hdr;

always_ff @(posedge clk or negedge rstn) begin
	if (!rstn) begin
		//eth_hdr.dest_mac <= 48'hFF_FF_FF_FF_FF_FF; // Broadcast
		eth_hdr.dest_mac <= 48'hD8_BB_C1_CC_34_53;
		eth_hdr.src_mac <= SOURCE_MAC;
		eth_hdr.ethertype <= 16'h08_00;

		ipv4_hdr.version <= 4'd4;
		ipv4_hdr.ihl <=	4'd5;
		ipv4_hdr.dscp <= 6'd0;
		ipv4_hdr.ecn <=	2'b00;
		ipv4_hdr.total_length <= 16'd20 + 16'd8 + 16'd1238; // 20 bytes is just header length
		ipv4_hdr.identification <= 16'd0;
		ipv4_hdr.flags <= 3'b010;
		ipv4_hdr.fragment_offset <= 13'd0;
		ipv4_hdr.ttl <= 8'd64;
		ipv4_hdr.protocol <= 8'd17; // UDP
		ipv4_hdr.header_checksum <= 16'd0; // Set to zero, needs to be computed
		ipv4_hdr.src_address <= IPV4_ADDRESS; // Uninitialized
		//ipv4_hdr.dest_address <= {8'd255, 8'd255, 8'd255, 8'd255}; // Broadcast
		ipv4_hdr.dest_address <= {8'd10, 8'd0, 8'd0, 8'd114};

		udp_hdr.src_port <= 16'd50_000;
		udp_hdr.dest_port <= 16'd50_000;
		udp_hdr.length <= 16'd8 + 16'd1238; // 1238 (data) + 8 (UDP header)
		udp_hdr.checksum <= '0;

		stage1_sum <= '{default: '0};
		stage2_sum <= '{default: '0};
		stage3_sum <= '{default: '0};
		stage4_sum <= '0;
		folded_sum <= '0;

		adc_pB_WrEn <= '0;
		packet_length_write <= '0;
		packet_length_WrEn <= '0;
		hdr_idx <= 16'd41; // 42 byte header.
		data_idx <= '0;
		adc_pB_data_write <= '0;
		adc_sample_RdEn <= '0;
	end else begin
		// Set all outputs to default.
		stage1_sum <= '{default: '0};
		stage2_sum <= '{default: '0};
		stage3_sum <= '{default: '0};
		stage4_sum <= '0;
		folded_sum <= '0;

		adc_pB_WrEn <= '0;
		packet_length_write <= '0;
		packet_length_WrEn <= '0;
		hdr_idx <= 16'd41; // 42 byte header.
		data_idx <= '0;
		adc_pB_data_write <= '0;
		adc_sample_RdEn <= '0;
		case(next)
			IDLE: begin
			end
			WAIT_FOR_DATA: begin
			end
			IPV4_CHECKSUM_S1: begin
				stage1_sum[0] <= {ipv4_hdr.version, ipv4_hdr.ihl, ipv4_hdr.dscp, ipv4_hdr.ecn} 	+ {ipv4_hdr.total_length};
				stage1_sum[1] <= {ipv4_hdr.identification} 										+ {ipv4_hdr.flags, ipv4_hdr.fragment_offset};
				stage1_sum[2] <= {ipv4_hdr.ttl, ipv4_hdr.protocol} 								+ {16'd0};
				stage1_sum[3] <= {ipv4_hdr.src_address[31:16]} 									+ {ipv4_hdr.src_address[15:0]};
				stage1_sum[4] <= {ipv4_hdr.dest_address[31:16]} 								+ {ipv4_hdr.dest_address[15:0]};
			end
			IPV4_CHECKSUM_S2: begin
				stage2_sum[0] <= stage1_sum[0] + stage1_sum[1];
				stage2_sum[1] <= stage1_sum[2] + stage1_sum[3];
				stage2_sum[2] <= stage1_sum[4];
			end
			IPV4_CHECKSUM_S3: begin
				stage3_sum[0] <= stage2_sum[0] + stage2_sum[1];
				stage3_sum[1] <= stage2_sum[2];
			end
			IPV4_CHECKSUM_S4: begin
				stage4_sum <= stage3_sum[0] + stage3_sum[1];
			end
			IPV4_CHECKSUM_S5: begin
				folded_sum <= {12'd0, stage4_sum[19:16]} + stage4_sum[15:0];
			end
			IPV4_CHECKSUM_S6: begin
				ipv4_hdr.header_checksum <= ~({15'd0, folded_sum[16]} + folded_sum[15:0]);
			end
			SEND_HDR: begin	
				adc_pB_WrEn <= '1;
				adc_pB_data_write <= {eth_hdr, ipv4_hdr, udp_hdr}[(hdr_idx*8) +: 8];
				hdr_idx <= hdr_idx - 16'd1;
			end
			SEND_TRANSITION: begin
				adc_pB_WrEn <= '1;
				adc_pB_data_write <= {eth_hdr, ipv4_hdr, udp_hdr}[(hdr_idx*8) +: 8];
				adc_sample_RdEn <= '1;
				data_idx <= data_idx + 16'd1;
			end
			SEND_DATA: begin
				adc_pB_WrEn <= '1;
				adc_pB_data_write <= adc_sample;
				adc_sample_RdEn <= '1;
				data_idx <= data_idx + 16'd1;
			end
			SEND_DATA_END: begin
				adc_pB_WrEn <= '1;
				adc_pB_data_write <= adc_sample;
				packet_length_write <= 16'd1280; // 42 byte header + 1238 byte data
				packet_length_WrEn <= '1;
			end
			default: begin
				eth_hdr <= 'x;
				ipv4_hdr <= 'x;
				udp_hdr <= 'x;

				stage1_sum <= '{default: 'x};
				stage2_sum <= '{default: 'x};
				stage3_sum <= '{default: 'x};
				stage4_sum <= 'x;
				folded_sum <= 'x;

				adc_pB_WrEn <= 'x;
				packet_length_write <= 'x;
				packet_length_WrEn <= 'x;
				hdr_idx <= 'x;
				data_idx <= 'x;
				adc_pB_data_write <= 'x;
				adc_sample_RdEn <= 'x;
			end
		endcase
	end
end



logic [7:0] buffer_data_1;
logic buffer_RdEn_1;
logic buffer_Empty_1;
//--------Copy here to design--------
	// Depth 4096, width 8, Output Register, Standard FIFO
	// Store packets.
	packet_buffer_fifo u_packet_buffer_fifo(
		.Reset(~rstn), //input Reset

		.Data(adc_pB_data_write), //input [7:0] Data
		.Wnum(adc_pB_occupancy), //output [12:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(adc_pB_WrEn), //input WrEn


		.Q(buffer_data_1), //output [7:0] Q
		.Rnum(), //output [12:0] Rnum
		.RdClk(ethernet_packet.RdClk), //input RdClk
		.RdEn(buffer_RdEn_1), //input RdEn


		.Empty(buffer_Empty_1), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [15:0] buffer_data_2;
logic buffer_RdEn_2;
logic buffer_Empty_2;
//--------Copy here to design--------
	// Depth 128, width 16, Output Register, Standard FIFO
	// Store length of each packet.
	packet_buffer_length_fifo u_packet_buffer_length_fifo(
		.Reset(~rstn), //input Reset

		.Data(packet_length_write), //input [15:0] Data
		.Wnum(), //output [3:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(packet_length_WrEn), //input WrEn


		.Q(buffer_data_2), //output [15:0] Q
		.Rnum(), //output [7:0] Rnum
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