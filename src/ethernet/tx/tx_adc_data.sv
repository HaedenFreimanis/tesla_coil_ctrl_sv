module tx_adc_data 
    import ethernet_frame_types_pkg::*;
	import ethernet_parameters_pkg::*;
(
    input   logic clk,
    input   logic rst,

    output  logic [7:0] m_axis_tdata,
    output  logic       m_axis_tvalid,
    output  logic       m_axis_tlast,
    input   logic       m_axis_tready,

    input   logic       adc_clk,
    input   logic [7:0] adc_data
);

localparam int HDR_BYTES  = 42;    // 14 eth + 20 ipv4 + 8 udp
localparam int DATA_BYTES = 1238;  // 1280 - 42

logic [12:0] adc_samples;
logic [7:0] adc_sample;
logic adc_sample_RdEn;

// 8 bits every adc_clk (25 MS/s).
// Depth 4096, width 8, no output register, first-word-fall-through
adc_fifo u_adc_fifo(
    .Reset(rst), //input Reset

    .Data(adc_data), //input [7:0] Data
    .WrClk(adc_clk), //input WrClk
    .WrEn(1'b1), //input WrEn

    .Q(adc_sample), //output [7:0] Q
    .RdClk(clk), //input RdClk
    .RdEn(adc_sample_RdEn), //input RdEn
    .Rnum(adc_samples), //output [12:0] Rnum

    .Empty(), //output Empty
    .Full() //output Full
);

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
	SEND_DATA,
	SEND_LAST,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge clk) begin
	if (rst) 	state <= IDLE;
	else		state <= next;
end

// Convention: each index describes the beat on the bus right now.
// i.e beats remaining after the one on the bus right now.
logic [15:0] hdr_idx;   // header byte on the bus (41 = first on the wire)
logic [15:0] data_idx;  

wire transfer = m_axis_tvalid && m_axis_tready;

always_comb begin
	next = XXX;
	case(state)
		IDLE: 	                                            next = WAIT_FOR_DATA;
		WAIT_FOR_DATA:      if (adc_samples > DATA_BYTES)	next = IPV4_CHECKSUM_S1;
			                else							next = WAIT_FOR_DATA;			//@ loopback
		IPV4_CHECKSUM_S1: 					                next = IPV4_CHECKSUM_S2;
		IPV4_CHECKSUM_S2: 					                next = IPV4_CHECKSUM_S3;
		IPV4_CHECKSUM_S3: 					                next = IPV4_CHECKSUM_S4;
		IPV4_CHECKSUM_S4: 					                next = IPV4_CHECKSUM_S5;
		IPV4_CHECKSUM_S5: 					                next = IPV4_CHECKSUM_S6;
		IPV4_CHECKSUM_S6: 					                next = SEND_HDR;
		SEND_HDR:           if (transfer && hdr_idx == 0)	next = SEND_DATA;
			                else							next = SEND_HDR;				//@ loopback
		SEND_DATA:          if (transfer && data_idx == 1)	next = SEND_LAST;
			                else							next = SEND_DATA;				//@ loopback
		SEND_LAST:          if (transfer)					next = IDLE;
                            else							next = SEND_LAST;				//@ loopback
		default:                                            next = XXX;
	endcase
end

// Datapath counters
always_ff @(posedge clk) begin
    if (rst)                               hdr_idx <= 16'(HDR_BYTES-1);
    else if (state == IDLE)                 hdr_idx <= 16'(HDR_BYTES-1);
    else if (state == SEND_HDR && transfer) hdr_idx <= hdr_idx - 1'b1;
end

always_ff @(posedge clk) begin
    if (rst)                               data_idx <= 16'(DATA_BYTES-1);
    else if (state == IDLE)                 data_idx <= 16'(DATA_BYTES-1);
    else if (state == SEND_DATA && transfer) data_idx <= data_idx - 1'b1;
end

eth_hdr_t eth_hdr;
ipv4_hdr_t ipv4_hdr;
udp_hdr_t udp_hdr;

logic [HDR_BYTES*8-1:0] hdr_bytes;
assign hdr_bytes = {eth_hdr, ipv4_hdr, udp_hdr};   

assign m_axis_tdata    = (state == SEND_HDR) ? hdr_bytes[hdr_idx*8 +: 8] : adc_sample;
assign adc_sample_RdEn = transfer && (state == SEND_DATA || state == SEND_LAST);

logic [19:0] stage1_sum [0:4];
logic [19:0] stage2_sum [0:2];
logic [19:0] stage3_sum [0:1];
logic [19:0] stage4_sum;
logic [16:0] folded_sum;

always_ff @(posedge clk) begin
	if (rst) begin
		eth_hdr.dest_mac    <= 48'hD8_BB_C1_CC_34_53;
		eth_hdr.src_mac     <= SOURCE_MAC;
		eth_hdr.ethertype   <= 16'h08_00;

		ipv4_hdr.version            <= 4'd4;
		ipv4_hdr.ihl                <= 4'd5;
		ipv4_hdr.dscp               <= 6'd0;
		ipv4_hdr.ecn                <= 2'b00;
		ipv4_hdr.total_length       <= 16'd20 + 16'd8 + 16'(DATA_BYTES);
		ipv4_hdr.identification     <= 16'd0;
		ipv4_hdr.flags              <= 3'b010;
		ipv4_hdr.fragment_offset    <= 13'd0;
		ipv4_hdr.ttl                <= 8'd64;
		ipv4_hdr.protocol           <= 8'd17; // UDP
		ipv4_hdr.header_checksum    <= 16'd0; // Set to zero, needs to be computed
		ipv4_hdr.src_address        <= IPV4_ADDRESS; // Uninitialized
		ipv4_hdr.dest_address       <= {8'd10, 8'd0, 8'd0, 8'd114};

		udp_hdr.src_port    <= 16'd50_000;
		udp_hdr.dest_port   <= 16'd50_000;
		udp_hdr.length      <= 16'd8 + 16'(DATA_BYTES); // 1238 (data) + 8 (UDP header)
		udp_hdr.checksum    <= '0;

		stage1_sum <= '{default: '0};
		stage2_sum <= '{default: '0};
		stage3_sum <= '{default: '0};
		stage4_sum <= '0;
		folded_sum <= '0;

        m_axis_tvalid <= 0;
        m_axis_tlast <= 0;
	end else begin
		// Set all outputs to default.
		stage1_sum <= '{default: '0};
		stage2_sum <= '{default: '0};
		stage3_sum <= '{default: '0};
		stage4_sum <= '0;
		folded_sum <= '0;

        m_axis_tvalid <= 0;
        m_axis_tlast <= 0;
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
			SEND_HDR, SEND_DATA: begin
                m_axis_tvalid <= 1;
            end
			SEND_LAST: begin
				m_axis_tvalid <= 1;
                m_axis_tlast <= 1;
			end
			default: begin
				eth_hdr     <= 'x;
				ipv4_hdr    <= 'x;
				udp_hdr     <= 'x;

				stage1_sum <= '{default: 'x};
				stage2_sum <= '{default: 'x};
				stage3_sum <= '{default: 'x};
				stage4_sum <= 'x;
				folded_sum <= 'x;

                m_axis_tvalid <= 0;
                m_axis_tlast <= 0;
			end
		endcase
	end
end


endmodule
