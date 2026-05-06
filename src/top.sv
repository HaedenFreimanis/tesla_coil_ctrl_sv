module top (
    // input clk_50m,

    // // Ethernet
    // output  logic       RGMII_TXC,
    // output  logic [3:0] RGMII_TXD,
    // output  logic       RGMII_TX_CTL,
    // input   logic       RGMII_RXC,
    // input   logic [3:0] RGMII_RXD,
    // input   logic       RGMII_RX_CTL,
    // output  logic       MDC,
    // inout   wire        MDIO,
    // output  logic       PHY_RST_N,

    // // All buttons active high
    // input   logic user_button0,
    // input   logic user_button1, // user rest
    // input   logic user_button2,

    // output  logic [5:0] led

    // input   logic       adc_dclk,
    // input   logic [7:0] adc_d,
    // output  logic       adc_reset

    // TANG 138k Dock Version:
    input   logic clk_50m,

    input   logic sys_rst_n,

    // Ethernet
    output  logic       RGMII_TXC,
    output  logic [3:0] RGMII_TXD,
    output  logic       RGMII_TX_CTL,
    input   logic       RGMII_RXC,
    input   logic [3:0] RGMII_RXD,
    input   logic       RGMII_RX_CTL,
    output  logic       MDC,
    inout   wire        MDIO,
    output  logic       PHY_RST_N,
    output  logic       PHY_CLK,

    output  logic [5:0] led
);

logic clk;
logic gtx_clk;
logic packet_consolidation_clk;
logic locked;
//--------Copy here to design--------
    Gowin_PLL_main u_PLL_main(
        .clkin(clk_50m),    //input     50m
        .init_clk(clk_50m), //input     50m
        .clkout0(clk),      //output    50m
        .clkout1(PHY_CLK),  //output    25m
        .clkout2(gtx_clk),  //output    125m
        .clkout3(packet_consolidation_clk),  //output    125m
        .lock(locked)       //output
);
//--------Copy end-------------------


// logic user_button1_debounced;
// debounce debounce0(
//     .clkin(clk),
//     .rstn(1'b1),
//     .button_in(user_button1),
//     .button_out(user_button1_debounced)
// );
// logic rstn;
// assign rstn = ~user_button1_debounced & locked;

// logic [32:0] adc_reset_counter;
// always_ff @(posedge clk or negedge rstn) begin
//     if (!rstn) begin
//         adc_reset <= '0;
//         adc_reset_counter <= '0;
//     end else begin
//         adc_reset_counter <= adc_reset_counter + 1;
//         adc_reset <= '0;
//         if (adc_reset_counter > 32'd100_000_000)
//             adc_reset_counter <= adc_reset_counter;
//         else if (adc_reset_counter > 32'd50_000_000)
//             adc_reset <= '1;
//     end
// end

// TANG 138k Dock Version:
logic user_button1_debounced;
debounce debounce0(
   .clkin(clk),
   .rstn(1'b1),
   .button_in(sys_rst_n),
   .button_out(user_button1_debounced)
);
logic rstn;
assign rstn = user_button1_debounced & locked;








ethernet_io u_ethernet_io (
    .rstn(rstn),
    .clk(clk),
    .gtx_clk(gtx_clk),
    .packet_consolidation_clk(packet_consolidation_clk),
    
    .rgmii_txc(RGMII_TXC),
    .rgmii_txd(RGMII_TXD),
    .rgmii_tx_ctl(RGMII_TX_CTL),

    .rgmii_rxc(RGMII_RXC),
    .rgmii_rxd(RGMII_RXD),
    .rgmii_rx_ctl(RGMII_RX_CTL),

    .rgmii_mdc(MDC),
    .rgmii_mdio(MDIO),

    .phy_reset_n(PHY_RST_N),

    // .adc_dclk(adc_dclk),
    // .adc_d(adc_d)

    // Tang 138k version
    .adc_dclk('0),
    .adc_d('0)
);


reg [31:0] counter;
reg [1:0] led_reg;
assign led[5] = led_reg[1];
assign led[4] = led_reg[0];
assign led[3:0] = 4'b0000;

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        counter <= 32'd0;
        led_reg <= 2'd0;
    end else begin
        counter <= counter + 1;
        led_reg <= counter[24:23];
    end
end


endmodule