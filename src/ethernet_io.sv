module ethernet_io 
	import ethernet_frame_types_pkg::*;
(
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

logic length_buffer_RdEn;
logic no_frames;
logic [15:0] frame_length;




ethernet_packet_if ethernet_packet_0();

adc_data_frame_creator adc_data_frame_creator (
	.rstn(rstn),			// input
	.clk_50m(clk_50m),		// input

	.adc_dclk(adc_dclk),	// input
	.adc_d(adc_d),			// input

	// .frame_data(tx_mac_data),				// output [7:0]
	// .frame_RdClk(tx_mac_clk),				// input
	// .frame_RdEn(tx_mac_ready),				// input

	// .frame_length(frame_length),			// output [15:0]
	// .frame_length_RdClk(tx_mac_clk),		// input
	// .frame_length_RdEn(length_buffer_RdEn),	// input
	// .no_frames(no_frames)					// output

	.ethernet_packet(ethernet_packet_0)
);


logic [7:0] tx_mac_data;
logic tx_mac_clk;
logic tx_mac_ready;

logic tx_mac_valid;
logic tx_mac_last;	

ethernet_io_FSM u_ethernet_io_FSM (
	.rstn(rstn),

	.tx_mac_data(tx_mac_data),		// output [7:0]
	.tx_mac_clk(tx_mac_clk),		// input
	.tx_mac_ready(tx_mac_ready),	// input

	.tx_mac_valid(tx_mac_valid),	// output
	.tx_mac_last(tx_mac_last),		// output



	// .length_buffer_RdEn    (length_buffer_RdEn),	// output
	// .packets_none          (no_frames),				// input
	// .packet_length         (frame_length),			// input [15:0]
	// .tx_mac_ready          (tx_mac_ready),			// input
	// .tx_mac_clk            (tx_mac_clk),			// input

	.ethernet_packet_0(ethernet_packet_0)


);


logic rx_mac_clk;
logic [7:0] rx_mac_data;
logic rx_mac_valid, rx_mac_last, rx_mac_error;

ethernet_rx u_ethernet_rx (
	.clk_50m(clk_50m),
	.rstn(rstn),
	.rx_mac_clk(rx_mac_clk),
	.rx_mac_data(rx_mac_data),
	.rx_mac_valid(rx_mac_valid),
	.rx_mac_last(rx_mac_last),
	.rx_mac_error(rx_mac_error)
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

		.clk                    (clk_50m), //input clk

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

assign phy_reset_n = rstn;

endmodule