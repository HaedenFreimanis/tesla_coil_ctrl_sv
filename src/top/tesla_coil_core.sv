// Board-independent design. Instantiated by top_dock.sv (Tang Mega 138K dock)
// and top_pcb.sv (FPGA_ControllerV2 PCB); see those files for the board switch.
module tesla_coil_core #(
    parameter bit PCB = 1'b0    // 0 = Tang 138K dock, 1 = FPGA_ControllerV2 PCB
) (
    input   logic       board_clk_50m,
    input   logic       reset_button_n,     // Raw reset button, active low (top fixes polarity)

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
    output  logic       PHY_CLK,            // 25 MHz for the PHY. Dock only (PCB PHY has its own crystal).

    // ADC (PCB only; ignored on the dock, which generates fake data)
    input   logic       adc_dclk,
    input   logic [7:0] adc_d,
    output  logic       adc_reset,

    output  logic [5:0] led
);






logic clk;
logic gtx_clk;
logic locked;
//--------Copy here to design--------
    Gowin_PLL_main u_PLL_main(
        .clkin(board_clk_50m),    //input     50m
        .init_clk(board_clk_50m), //input     50m
        .clkout0(clk),      //output    50m
        .clkout1(PHY_CLK),  //output    25m
        .clkout2(gtx_clk),  //output    125m
        .clkout3(),         //output    125m
        .lock(locked)       //output
);
//--------Copy end-------------------

logic board_clk_50m_rst;
reset_conditioner #(
    .HOLD_BITS(20)          // 2^20 cycles ≈ 20 ms @ 50 MHz
) u_reset_conditioner (
    .clk_ref(board_clk_50m),    // input
    .btn_n(reset_button_n),     // input
    .pll_locked(locked),        // input
    .rst(board_clk_50m_rst)     // output    
);

logic rst;
reset_sync u_reset_sync (
    .arst(board_clk_50m_rst),   // input
    .clk(clk),                  // input
    .rst(rst)                   // output
);


// logic reset_button_n_debounced;
// debounce debounce0(
//    .clkin(clk),
//    .rstn(1'b1),
//    .button_in(reset_button_n),
//    .button_out(reset_button_n_debounced)
// );
// logic rstn;
// assign rstn = reset_button_n_debounced & locked;


// ADC reset pulse: high from ~1 s to ~2 s after reset is released, then low.
// Only connected on the PCB; unused (and removed by synthesis) on the dock.
logic [31:0] adc_reset_counter;
always_ff @(posedge clk) begin
    if (rst) begin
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


ethernet_io #(
    .PCB(PCB)
) u_ethernet_io (
    .rst(rst),
    .clk(clk),
    .gtx_clk(gtx_clk),

    .rgmii_txc(RGMII_TXC),
    .rgmii_txd(RGMII_TXD),
    .rgmii_tx_ctl(RGMII_TX_CTL),

    .rgmii_rxc(RGMII_RXC),
    .rgmii_rxd(RGMII_RXD),
    .rgmii_rx_ctl(RGMII_RX_CTL),

    .rgmii_mdc(MDC),
    .rgmii_mdio(MDIO),

    .phy_reset_n(PHY_RST_N),

    .adc_dclk(adc_dclk),
    .adc_d(adc_d)
);


reg [31:0] counter;
reg [1:0] led_reg;
assign led[5] = led_reg[1];
assign led[4] = led_reg[0];
assign led[3:0] = 4'b0000;

always @(posedge clk) begin
    if (rst) begin
        counter <= 32'd0;
        led_reg <= 2'd0;
    end else begin
        counter <= counter + 1;
        led_reg <= counter[24:23];
    end
end


endmodule
