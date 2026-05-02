module top (
    input clk_50m,

    // SPI Flash Memory
    inout FLASH_SPI_CSN,
    inout FLASH_SPI_MISO,
    inout FLASH_SPI_MOSI,
    inout FLASH_SPI_CLK,
    inout FLASH_SPI_HOLDN,
    inout FLASH_SPI_WPN,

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


    // TANG TEST
//    output PHY_CLK,
//    output RGMII_GTXCLK,
//    output RGMII_RST_N,
//    output RGMII_TXEN,
    
    // All buttons active high
    input           user_button0,
    input           user_button1, // user rest
    input           user_button2,

    // For 138k Dock
//    input           sys_rst_n,

    input TCK_IN,
    input TMS_IN,
    input TDI_IN,
    output TDO_OUT,

    inout [5:0]    led,

//    output IN1,
//    output IN2,
//    output IN3,
//    output IN4

    input   logic       adc_dclk,
    input   logic [7:0] adc_d,
    output  logic       adc_reset
);

assign TDO_OUT = 'z;

// TANG STUFF
//assign RGMII_GTXCLK = gtx_clk;
//assign RGMII_RST_N = rstn;

wire user_button1_debounced;
debounce debounce0(
    .clkin(clk_50m),
    .rstn(1'b1),
    .button_in(user_button1),
    .button_out(user_button1_debounced)
);
wire rstn = ~user_button1_debounced;

 //For 138K dock
//wire user_button1_debounced;
//debounce debounce0(
//    .clkin(clk_50m),
//    .rstn(1'b1),
//    .button_in(sys_rst_n),
//    .button_out(user_button1_debounced)
//);
//wire rstn = user_button1_debounced;

logic [32:0] adc_reset_counter;
always_ff @(posedge clk_50m or negedge rstn) begin
    if (!rstn) begin
        adc_reset <= '0;
        adc_reset_counter <= '0;
    end else begin
        adc_reset_counter <= adc_reset_counter + 1;
        adc_reset <= '0;
        if (adc_reset_counter > 32'd100_000_000)
            adc_reset_counter <= adc_reset_counter;
        else if (adc_reset_counter > 32'd50_000_000)
            adc_reset <= '1;
    end
end




    ethernet_io u_ethernet_io (
        .clk_50m        (clk_50m),
        .rstn        (rstn),
        
        .rgmii_txc      (RGMII_TXC),
        .rgmii_txd      (RGMII_TXD),
        .rgmii_tx_ctl   (RGMII_TX_CTL),

        .rgmii_rxc      (RGMII_RXC),
        .rgmii_rxd      (RGMII_RXD),
        .rgmii_rx_ctl   (RGMII_RX_CTL),

        .rgmii_mdc      (MDC),
        .rgmii_mdio     (MDIO),

        .phy_reset_n    (PHY_RST_N),

        .adc_dclk       (adc_dclk),
        .adc_d          (adc_d)
    );


reg [31:0] counter;
reg [1:0] led_reg;
assign led[5] = led_reg[1];
assign led[4] = led_reg[0];
assign led[3:0] = 4'b0000;

always @(posedge clk_50m or negedge rstn) begin
    if (!rstn) begin
        counter <= 32'd0;
        led_reg <= 2'd0;
    end else begin
        counter <= counter + 1;
        led_reg <= counter[24:23];
    end
end


endmodule