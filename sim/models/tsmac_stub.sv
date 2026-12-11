// Simulation stand-in for the Gowin Triple_Speed_Ethernet_MAC_Top, with the
// same ports as the instance in ethernet_io.sv, so ethernet_io itself can be
// simulated with its real wiring.
//
//   - tx_mac_clk = gtx_clk (1000 Mbps). The TX user interface is
//     tsmac_tx_model (preamble, ready, IFG, protocol checks).
//   - rx_mac_clk = rgmii_rxc. The RX user interface outputs come from rx_*_q,
//     which the testbench drives hierarchically (see tb_ethernet_io).
//   - RGMII, statistics, pause and MIIM outputs are tied off; MDIO is
//     released (mdio_oen = 1).
`timescale 1ns/1ps

module Triple_Speed_Ethernet_MAC_Top (
    input   wire        gtx_clk,

    input   wire        rgmii_rxc,
    input   wire        rgmii_rx_ctl,
    input   wire [3:0]  rgmii_rxd,

    output  wire        rgmii_txc,
    output  wire        rgmii_tx_ctl,
    output  wire [3:0]  rgmii_txd,

    input   wire        speedis1000,
    input   wire        speedis10,
    input   wire        duplex_status,

    input   wire        rstn,

    output  wire        rx_mac_clk,
    output  wire        rx_mac_valid,
    output  wire [7:0]  rx_mac_data,
    output  wire        rx_mac_last,
    output  wire        rx_mac_error,
    output  wire        rx_statistics_valid,
    output  wire [26:0] rx_statistics_vector,

    output  wire        tx_mac_clk,
    input   wire        tx_mac_valid,
    input   wire [7:0]  tx_mac_data,
    input   wire        tx_mac_last,
    input   wire        tx_mac_error,
    output  wire        tx_mac_ready,
    output  wire        tx_collision,
    output  wire        tx_retransmit,
    output  wire        tx_statistics_valid,
    output  wire [28:0] tx_statistics_vector,

    input   wire        rx_fcs_fwd_ena,
    input   wire        rx_jumbo_ena,
    output  wire        rx_pause_req,
    output  wire [15:0] rx_pause_val,

    input   wire        tx_fcs_fwd_ena,
    input   wire        tx_ifg_delay_ena,
    input   wire [7:0]  tx_ifg_delay,
    input   wire        tx_pause_req,
    input   wire [15:0] tx_pause_val,
    input   wire [47:0] tx_pause_source_addr,

    input   wire        clk,

    input   wire [4:0]  miim_phyad,
    input   wire [4:0]  miim_regad,
    input   wire [15:0] miim_wrdata,
    input   wire        miim_wren,
    input   wire        miim_rden,
    output  wire [15:0] miim_rddata,
    output  wire        miim_rddata_valid,
    output  wire        miim_busy,
    output  wire        mdc,
    input   wire        mdio_in,
    output  wire        mdio_out,
    output  wire        mdio_oen
);

// ---------------------------------------------------------------- TX
assign tx_mac_clk = gtx_clk;

tsmac_tx_model tx (
    .tx_mac_clk(gtx_clk), .arst(!rstn),
    .tx_mac_data(tx_mac_data), .tx_mac_valid(tx_mac_valid),
    .tx_mac_last(tx_mac_last), .tx_mac_ready(tx_mac_ready)
);

// ---------------------------------------------------------------- RX
logic       rx_valid_q = 0, rx_last_q = 0, rx_error_q = 0;
logic [7:0] rx_data_q  = 0;

assign rx_mac_clk   = rgmii_rxc;
assign rx_mac_valid = rx_valid_q;
assign rx_mac_data  = rx_data_q;
assign rx_mac_last  = rx_last_q;
assign rx_mac_error = rx_error_q;

// ---------------------------------------------------------------- tie-offs
assign rgmii_txc            = gtx_clk;
assign rgmii_tx_ctl         = 1'b0;
assign rgmii_txd            = 4'd0;
assign rx_statistics_valid  = 1'b0;
assign rx_statistics_vector = '0;
assign tx_collision         = 1'b0;
assign tx_retransmit        = 1'b0;
assign tx_statistics_valid  = 1'b0;
assign tx_statistics_vector = '0;
assign rx_pause_req         = 1'b0;
assign rx_pause_val         = '0;
assign miim_rddata          = '0;
assign miim_rddata_valid    = 1'b0;
assign miim_busy            = 1'b0;
assign mdc                  = 1'b0;
assign mdio_out             = 1'b0;
assign mdio_oen             = 1'b1;

endmodule
