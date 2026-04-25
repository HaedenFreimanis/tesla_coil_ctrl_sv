module ethernet_io #(
    parameter [47:0]    SOURCE_MAC                  = 48'h00_11_22_33_44_55
)(
    input   logic       clk_50m,
    input   logic       rstn,

    output  logic       rgmii_txc,
    output  logic [3:0] rgmii_txd,
    output  logic       rgmii_tx_ctl,

    input   logic       rgmii_rxc,
    input   logic [3:0] rgmii_rxd,
    input   logic       rgmii_rx_ctl,

    output  logic       rgmii_mdc,
    inout   wire        rgmii_mdio,

    output  logic       phy_reset_n,

    input   logic       adc_dclk,
    input   logic [7:0] adc_d

);


typedef struct packed {
	logic [47:0] dest_mac;
	logic [47:0] src_mac;
	logic [15:0] ethertype;
} eth_hdr_t;

typedef struct packed {
	logic [3:0] version;
	logic [3:0] ihl;
	logic [5:0] dscp;
	logic [1:0] ecn;
	logic [15:0] total_length;
	logic [15:0] identification;
	logic [2:0] flags;
	logic [12:0] fragment_offset;
	logic [7:0] ttl;
	logic [7:0] protocol;
	logic [15:0] header_checksum;
	logic [31:0] src_address;
	logic [31:0] dest_address;
} ipv4_hdr_t;

typedef struct packed {
	logic [15:0] src_port;
	logic [15:0] dest_port;
	logic [15:0] length;
	logic [15:0] checksum;
} udp_hdr_t;

eth_hdr_t eth_hdr;
ipv4_hdr_t ipv4_hdr;
udp_hdr_t udp_hdr;




logic [12:0] num_adc_sample;
//--------Copy here to design--------
	adc_fifo u_adc_fifo(
		.Reset(~rstn), //input Reset

		.Data(adc_d), //input [7:0] Data
		.WrClk(adc_dclk), //input WrClk
		.WrEn(1'b1), //input WrEn


		.Q(), //output [7:0] Q
		.RdClk(), //input RdClk
		.RdEn(), //input RdEn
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
	SEND_ETH_HDR,
	SEND_IPV4_HDR,
	SEND_UDP_HDR,
	SEND_DATA,
	XXX
} state_e;

state_e state, next;

always_ff @(posedge clk_50m or negedge rstn) begin
	if (!rstn) 	state <= IDLE;
	else		state <= next;
end

logic [12:0] adc_pB_occupancy;
logic adc_pB_WrEn;

always_comb begin
	next = XXX;
	case(state)
		IDLE: begin	
											next = WAIT_FOR_DATA;
		end
		WAIT_FOR_DATA: begin
			if (num_adc_sample > 1238 && // 1280-42 = 1238, where 42 is the total header size (14+20+8)
				adc_pB_occupancy < 2048)	next = IPV4_CHECKSUM_S1;
			else							next = WAIT_FOR_DATA;				//@ loopback
		end
		IPV4_CHECKSUM_S1: 					next = IPV4_CHECKSUM_S2;
		IPV4_CHECKSUM_S2: 					next = IPV4_CHECKSUM_S3;
		IPV4_CHECKSUM_S3: 					next = IPV4_CHECKSUM_S4;
		IPV4_CHECKSUM_S4: 					next = IPV4_CHECKSUM_S5;
		IPV4_CHECKSUM_S5: 					next = IPV4_CHECKSUM_S6;
		IPV4_CHECKSUM_S6: 					next = SEND_ETH_HDR;
		SEND_ETH_HDR: begin
		end
		SEND_IPV4_HDR: begin
		end
		SEND_UDP_HDR: begin
		end
		SEND_DATA: begin
		end
		default: next = XXX;
	endcase
end

logic [19:0] stage1_sum [0:4];
logic [19:0] stage2_sum [0:2];
logic [19:0] stage3_sum [0:1];
logic [19:0] stage4_sum;
logic [16:0] folded_sum;



always_ff @(posedge clk_50m or negedge rstn) begin
	if (!rstn) begin
		eth_hdr.dest_mac <= 48'hFF_FF_FF_FF_FF_FF; // Broadcast
		eth_hdr.src_mac <= SOURCE_MAC;
		eth_hdr.ethertype <= 16'h08_00;

		ipv4_hdr.version <= 4'd4;
		ipv4_hdr.ihl <=	4'd5;
		ipv4_hdr.dscp <= 6'd0;
		ipv4_hdr.ecn <=	2'b00;
		ipv4_hdr.total_length <= 16'd20; // 20 bytes is just header length
		ipv4_hdr.identification <= 16'd0;
		ipv4_hdr.flags <= 3'b010;
		ipv4_hdr.fragment_offset <= 13'd0;
		ipv4_hdr.ttl <= 8'd64;
		ipv4_hdr.protocol <= 8'd17; // UDP
		ipv4_hdr.header_checksum <= 16'd0; // Set to zero, needs to be computed
		ipv4_hdr.src_address <= {8'd0, 8'd0, 8'd0, 8'd0}; // Uninitialized
		ipv4_hdr.dest_address <= {8'd255, 8'd255, 8'd255, 8'd255}; // Broadcast

		udp_hdr.src_port <= 16'd50_000;
		udp_hdr.dest_port <= 16'd50_000;
		udp_hdr.length <= 16'd1246; // 1238 (data) + 8 (UDP header)
		udp_hdr.checksum <= '0;

		stage1_sum <= '{default: '0};
		stage2_sum <= '{default: '0};
		stage3_sum <= '{default: '0};
		stage4_sum <= '0;
		folded_sum <= '0;

		adc_pB_WrEn <= '0;
	end else begin
		// Set all outputs to default.
		stage1_sum <= '{default: '0};
		stage2_sum <= '{default: '0};
		stage3_sum <= '{default: '0};
		stage4_sum <= '0;
		folded_sum <= '0;

		adc_pB_WrEn <= '0;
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
			SEND_ETH_HDR: begin
			end
			SEND_IPV4_HDR: begin
			end
			SEND_UDP_HDR: begin
			end
			SEND_DATA: begin
			end
			default: {} <= 'x;// Put {outputs} <= 'x;
		endcase
	end
end


















logic tx_mac_clk;
logic [7:0] tx_mac_data;
logic tx_mac_valid;
logic tx_mac_ready;
logic tx_mac_last;

//--------Copy here to design--------
	// Depth 4096, width 8, no output register, first-word-fall-through
	// Store packets.

	packet_buffer_fifo u_adc_packet_buffer_fifo(
		.Reset(~rstn), //input Reset

		.Data(), //input [7:0] Data
		.Wnum(adc_pB_occupancy), //output [12:0] Wnum
		.WrClk(clk_50m), //input WrClk
		.WrEn(adc_pB_WrEn), //input WrEn


		.Q(tx_mac_data), //output [7:0] Q
		.Rnum(), //output [12:0] Rnum
		.RdClk(tx_mac_clk), //input RdClk
		.RdEn(tx_mac_ready), //input RdEn


		.Empty(), //output Empty
		.Full() //output Full
	);

//--------Copy end-------------------

logic packets_none;
logic [15:0] packet_length;
logic length_buffer_RdEn;

//--------Copy here to design--------
	// Depth 8, width 16, no output register, first-word-fall-through
	// Store length of each packet.

	packet_buffer_length_fifo u_adc_packet_buffer_length_fifo(
		.Reset(~rstn), //input Reset

		.Data(), //input [15:0] Data
		.Wnum(), //output [3:0] Wnum
		.WrClk(clk_50m), //input WrClk
		.WrEn(), //input WrEn


		.Q(packet_length), //output [15:0] Q
		.Rnum(), //output [3:0] Rnum
		.RdClk(tx_mac_clk), //input RdClk
		.RdEn(length_buffer_RdEn), //input RdEn


		.Empty(packets_none), //output Empty
		.Full() //output Full
	);

//--------Copy end-------------------

logic rstn_tx_mac_clk_domain;
Reset_Bridge u_Reset_Bridge_ethTx (
	.external_rstn(rstn),
	.clock        (tx_mac_clk),
	.internal_rstn(rstn_tx_mac_clk_domain)
);

ethernet_io_FSM ethernet_io_FSM (
	.length_buffer_RdEn    (length_buffer_RdEn),
	.tx_mac_valid          (tx_mac_valid),
	.tx_mac_last           (tx_mac_last),
	.packets_none          (packets_none),
	.packet_length         (packet_length),
	.tx_mac_ready          (tx_mac_ready),
	.tx_mac_clk            (tx_mac_clk),
	.rstn_tx_mac_clk_domain(rstn_tx_mac_clk_domain)
);

logic gtx_clk;
//--------Copy here to design--------
    Gowin_PLL_Eth u_Gowin_PLL_Eth(
        .clkin      (clk_50m), //input  clkin 50 MHz
        .init_clk   (clk_50m), //input  init_clk 50 MHz
        .clkout0    (gtx_clk) //output  clkout0 125 MHz
    );
//--------Copy end-------------------

//--------Copy here to design--------
    Gowin_DLLDLY RGMII_TXC_DLLDLY (
        .clkout     (rgmii_txc), //output clkout
        .clkin      (gtx_clk) //input clkin
    );
//--------Copy end-------------------

// Note: RGMII input delay is set to 0ns
//--------Copy here to design--------
	Triple_Speed_Ethernet_MAC_Top your_instance_name(
		.gtx_clk                (gtx_clk), //input gtx_clk 125 MHz

		.rgmii_rxc              (rgmii_rxc), //input rgmii_rxc
		.rgmii_rx_ctl           (rgmii_rx_ctl), //input rgmii_rx_ctl
		.rgmii_rxd              (rgmii_rxd), //input [3:0] rgmii_rxd

		.rgmii_txc              (), //output rgmii_txc
		.rgmii_tx_ctl           (rgmii_tx_ctl), //output rgmii_tx_ctl
		.rgmii_txd              (rgmii_txd), //output [3:0] rgmii_txd

		.speedis1000            (1'b1), //input speedis1000
		.speedis10              (1'b0), //input speedis10
		.duplex_status          (1'b0), //input duplex_status

		.rstn                   (rstn), //input rstn

		.rx_mac_clk             (), //output rx_mac_clk
		.rx_mac_valid           (), //output rx_mac_valid
		.rx_mac_data            (), //output [7:0] rx_mac_data
		.rx_mac_last            (), //output rx_mac_last
		.rx_mac_error           (), //output rx_mac_error
		.rx_statistics_valid    (), //output rx_statistics_valid
		.rx_statistics_vector   (), //output [26:0] rx_statistics_vector

		.tx_mac_clk             (tx_mac_clk), //output tx_mac_clk
		.tx_mac_valid           (tx_mac_valid), //input tx_mac_valid
		.tx_mac_data            (tx_mac_data), //input [7:0] tx_mac_data
		.tx_mac_last            (tx_mac_last), //input tx_mac_last
		.tx_mac_error           (1'b0), //input tx_mac_error
		.tx_mac_ready           (tx_mac_ready), //output tx_mac_ready
		.tx_collision           (), //output tx_collision
		.tx_retransmit          (), //output tx_retransmit
		.tx_statistics_valid    (), //output tx_statistics_valid
		.tx_statistics_vector   (), //output [28:0] tx_statistics_vector

		.rx_fcs_fwd_ena         (1'b0), //input rx_fcs_fwd_ena
		.rx_jumbo_ena           (1'b0), //input rx_jumbo_ena 
		.rx_pause_req           (), //output rx_pause_req
		.rx_pause_val           (), //output [15:0] rx_pause_val

		.tx_fcs_fwd_ena         (1'b0), //input tx_fcs_fwd_ena 0=FCS automatically calulated
		.tx_ifg_delay_ena       (1'b0), //input tx_ifg_delay_ena 0=IFG 12 Bytes and config disabled
		.tx_ifg_delay           (8'd12), //input [7:0] tx_ifg_delay
		.tx_pause_req           (1'b0), //input tx_pause_req
		.tx_pause_val           (16'b0), //input [15:0] tx_pause_val
		.tx_pause_source_addr   (48'b0), //input [47:0] tx_pause_source_addr

		.clk                    (clk_50m), //input clk

		.miim_phyad             (), //input [4:0] miim_phyad
		.miim_regad             (), //input [4:0] miim_regad
		.miim_wrdata            (), //input [15:0] miim_wrdata
		.miim_wren              (), //input miim_wren
		.miim_rden              (), //input miim_rden
		.miim_rddata            (), //output [15:0] miim_rddata
		.miim_rddata_valid      (), //output miim_rddata_valid
		.miim_busy              (), //output miim_busy
		.mdc                    (rgmii_mdc), //output mdc
		.mdio_in                (mdio_in), //input mdio_in
		.mdio_out               (mdio_out), //output mdio_out
		.mdio_oen               (mdio_oen) //output mdio_oen
	);
//--------Copy end-------------------

assign mdio_in = rgmii_mdio;
assign rgmii_mdio = (!mdio_oen) ? mdio_out : 1'bz;

assign phy_reset_n = rstn;

endmodule