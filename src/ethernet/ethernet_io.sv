module ethernet_io #(
	parameter bit PCB = 1'b0	// 0 = Tang 138K dock, 1 = FPGA_ControllerV2 PCB
)
(
	input   logic       rst,
    input   logic       clk,		// Generic Clock
	input	logic		gtx_clk,	// 125 MHz
    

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

localparam int SRC_ADC = 0;
localparam int SRC_ARP = 1;

logic [1:0][7:0] 	src_tdata;
logic [1:0]			src_tvalid, src_tlast, src_tready;

tx_adc_data u_tx_adc_data(
	.clk(clk),		// input
	.rst(rst),	// input

	.m_axis_tdata	(src_tdata	[SRC_ADC]),	// output [7:0]
	.m_axis_tvalid	(src_tvalid	[SRC_ADC]),	// output
	.m_axis_tlast	(src_tlast	[SRC_ADC]),	// output
	.m_axis_tready	(src_tready	[SRC_ADC]),	// input

	.adc_clk(adc_dclk),	// input
	.adc_data(adc_d)	// input [7:0]
);

logic [79:0] arp_event_data;
logic arp_event_fifo_empty, arp_event_fifo_rd_en;

tx_arp_response u_tx_arp_response(
	.clk(clk),		// input
	.rst(rst),	// input

	.arp_event_data(arp_event_data),    			// input{Sender Hardware Address 48 bit, Sender Protocol Address 32 bit}
	.arp_event_fifo_empty(arp_event_fifo_empty),   	// input
	.arp_event_fifo_rd_en(arp_event_fifo_rd_en),	// output

	.m_axis_tdata	(src_tdata	[SRC_ARP]),	// output [7:0]
	.m_axis_tvalid	(src_tvalid	[SRC_ARP]),	// output
	.m_axis_tlast	(src_tlast	[SRC_ARP]),	// output
	.m_axis_tready	(src_tready	[SRC_ARP])  // input
);


logic [7:0] consolidated_tdata;
logic consolidated_tvalid, consolidated_tlast, consolidated_tready;

axis_packet_arbiter #(
	.N(2)
) u_axis_packet_arbiter (
	.clk(clk),		// input
	.rst(rst),		// input

	.s_axis_tdata	(src_tdata),	// input [N-1:0][7:0]
	.s_axis_tvalid	(src_tvalid),	// input [N-1:0]
	.s_axis_tlast	(src_tlast),	// input [N-1:0]
	.s_axis_tready	(src_tready),	// output [N-1:0]

	.m_axis_tdata	(consolidated_tdata),	// output [7:0]
	.m_axis_tvalid	(consolidated_tvalid),	// output
	.m_axis_tlast	(consolidated_tlast),	// output
	.m_axis_tready	(consolidated_tready)	// input
);

logic [7:0] tx_mac_data;
logic tx_mac_clk;
logic tx_mac_ready;

logic tx_mac_valid;
logic tx_mac_last;	

tx_manager u_tx_manager (
	.clk(clk),		// input
	.rst(rst),		// input

	.s_axis_tdata	(consolidated_tdata),	// input [7:0]
	.s_axis_tvalid	(consolidated_tvalid),	// input
	.s_axis_tlast	(consolidated_tlast),	// input
	.s_axis_tready	(consolidated_tready),	// output

	.tx_mac_data	(tx_mac_data),	// output [7:0]
	.tx_mac_clk		(tx_mac_clk),	// input
	.tx_mac_ready	(tx_mac_ready),	// input

	.tx_mac_valid	(tx_mac_valid),	// output
	.tx_mac_last	(tx_mac_last)	// output
);



logic mdio_in, mdio_out, mdio_oen;

logic 		rx_mac_clk;
logic [7:0] rx_mac_data;
logic 		rx_mac_valid, rx_mac_last, rx_mac_error;

// RGMII TXC: the PCB's PHY needs TXC delayed relative to the data; the dock's does not.
generate
	if (PCB) begin : g_txc_pcb
		Gowin_DLLDLY RGMII_TXC_DLLDLY (
			.clkout     (rgmii_txc), //output clkout
			.clkin      (gtx_clk) //input clkin
		);
	end else begin : g_txc_dock
		assign rgmii_txc = gtx_clk;
	end
endgenerate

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

		.rstn                   (~rst), //input rstn

		.rx_mac_clk             (rx_mac_clk), //output rx_mac_clk
		.rx_mac_valid           (rx_mac_valid), //output rx_mac_valid
		.rx_mac_data            (rx_mac_data), //output [7:0] rx_mac_data
		.rx_mac_last            (rx_mac_last), //output rx_mac_last
		.rx_mac_error           (rx_mac_error), //output rx_mac_error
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

		.clk                    (clk), //input clk

		.miim_phyad             ('0), //input [4:0] miim_phyad
		.miim_regad             ('0), //input [4:0] miim_regad
		.miim_wrdata            ('0), //input [15:0] miim_wrdata
		.miim_wren              ('0), //input miim_wren
		.miim_rden              ('0), //input miim_rden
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

assign phy_reset_n = ~rst;




// ---- RX ----

rx_manager u_rx_manager (
	.clk(clk),	// input
	.rst(rst), 	// input

	.arp_event_data(arp_event_data),    			// output {Sender Hardware Address 48 bit, Sender Protocol Address 32 bit} 
	.arp_event_fifo_empty(arp_event_fifo_empty), 	// output
	.arp_event_fifo_rd_en(arp_event_fifo_rd_en), 	// input
	
	.rx_mac_clk(rx_mac_clk), 		// input
	.rx_mac_data(rx_mac_data), 		// input [7:0]
	.rx_mac_valid(rx_mac_valid), 	// input
	.rx_mac_last(rx_mac_last), 		// input
	.rx_mac_error(rx_mac_error) 	// input
);

endmodule
