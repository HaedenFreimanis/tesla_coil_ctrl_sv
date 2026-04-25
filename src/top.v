module top (
    input clk_50MHz,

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
    input   logic [7:0] adc_d
);

// TANG STUFF
//assign RGMII_GTXCLK = gtx_clk;
//assign RGMII_RST_N = rstn;

wire user_button1_debounced;
debounce debounce0(
    .clkin(clk_50MHz),
    .rstn(1'b1),
    .button_in(user_button1),
    .button_out(user_button1_debounced)
);
wire rstn = ~user_button1_debounced;

 //For 138K dock
//wire user_button1_debounced;
//debounce debounce0(
//    .clkin(clk_50MHz),
//    .rstn(1'b1),
//    .button_in(sys_rst_n),
//    .button_out(user_button1_debounced)
//);
//wire rstn = user_button1_debounced;



    ethernet_io u_ethernet_io (
        .clk_50m        (clk_50MHz),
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




wire CORE_CLK;
wire DDR_CLK;
wire AHB_CLK;
wire APB_CLK;
wire RTC_CLK;

wire pll0_lock;
//--------Copy here to design--------
Gowin_PLL_AE350 u_Gowin_PLL_AE350 (
    .clkout0(DDR_CLK),      //output    clkout0     50 MHz
    .clkout1(CORE_CLK),     //output    clkout1     50 MHz
    .clkout2(AHB_CLK),      //output    clkout2     50 MHz
    .clkout3(APB_CLK),      //output    clkout3     50 MHz
    .clkout4(RTC_CLK),      //output    clkout4     10 MHz
    .clkin(clk_50MHz),      //input     clkin
    .init_clk(clk_50MHz),   //input     init_clk
    .lock(pll0_lock)        //output    lock
);
//--------Copy end-------------------
wire all_pll_locked = pll0_lock;




//wire TCK_IN;
//wire TMS_IN;
wire TRST_IN;
//wire TDI_IN;

//assign TCK_IN  = 1'b0; // Clock inactive (Low)
//assign TMS_IN  = 1'b1; // Test Mode Select inactive (High - usually Run-Test/Idle state)
assign TRST_IN = 1'b1; // Test Reset inactive (High)
//assign TDI_IN  = 1'b1; // Test Data In inactive (High - usually no operation)







assign led[2] = all_pll_locked;
assign led[3] = rstn & all_pll_locked;



reg [31:0] counter;
reg [1:0] led_reg;
assign led[5] = led_reg[1];

always @(posedge clk_50MHz or negedge rstn) begin
    if (!rstn) begin
        counter <= 32'd0;
        led_reg <= 2'd0;
    end else begin
        counter <= counter + 1;
        led_reg <= counter[24:23];
    end
end













//--------Copy here to design--------
RiscV_AE350_SOC_Top u_RiscV_AE350_SOC_Top(
    .FLASH_SPI_CSN(FLASH_SPI_CSN), //inout FLASH_SPI_CSN
    .FLASH_SPI_MISO(FLASH_SPI_MISO), //inout FLASH_SPI_MISO
    .FLASH_SPI_MOSI(FLASH_SPI_MOSI), //inout FLASH_SPI_MOSI
    .FLASH_SPI_CLK(FLASH_SPI_CLK), //inout FLASH_SPI_CLK
    .FLASH_SPI_HOLDN(FLASH_SPI_HOLDN), //inout FLASH_SPI_HOLDN
    .FLASH_SPI_WPN(FLASH_SPI_WPN), //inout FLASH_SPI_WPN    

    .TCK_IN(TCK_IN), //input TCK_IN
    .TMS_IN(TMS_IN), //input TMS_IN
    .TRST_IN(TRST_IN), //input TRST_IN
    .TDI_IN(TDI_IN), //input TDI_IN
    .TDO_OUT(TDO_OUT), //output TDO_OUT
    .TDO_OE(TDO_OE), //output TDO_OE

    .GPIO({led[1:0]}), //inout [31:0] GPIO

    .EXT_INT({15'b0, intr_ethernet}), //input [15:0] EXT_INT

    .CORE_CLK(CORE_CLK), //input CORE_CLK
    .DDR_CLK(DDR_CLK), //input DDR_CLK
    .AHB_CLK(AHB_CLK), //input AHB_CLK
    .APB_CLK(APB_CLK), //input APB_CLK
    .RTC_CLK(RTC_CLK), //input RTC_CLK

    .POR_RSTN(all_pll_locked),        // AE350 CPU core power on reset, 0 is reset state
    .HW_RSTN(rstn & all_pll_locked)      // AE350 hardware reset, 0 is reset state
);
//--------Copy end-------------------





endmodule