// ===== BOARD SWITCH =====
// Tang Mega 138K dock:   Top Module = top_dock, enable constraints/dock.cst + dock.sdc,
//                        disable constraints/pcb.cst + pcb.sdc
// FPGA_ControllerV2 PCB: Top Module = top_pcb,  enable constraints/pcb.cst + pcb.sdc,
//                        disable constraints/dock.cst + dock.sdc
// (Project > Configuration > Synthesize > Top Module; enable/disable files in the Design tab.)
//
// Dock version: fake ADC ramp (25 MS/s, matches the ADC3908S025), RGMII TXC driven directly,
// FPGA supplies the PHY's 25 MHz clock, active-low reset button.
module top_dock (
    input   logic       board_clk_50m,
    input   logic       sys_rst_n,      // Active low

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

tesla_coil_core #(
    .PCB(1'b0)
) u_core (
    .board_clk_50m  (board_clk_50m),
    .reset_button_n (sys_rst_n),

    .RGMII_TXC      (RGMII_TXC),
    .RGMII_TXD      (RGMII_TXD),
    .RGMII_TX_CTL   (RGMII_TX_CTL),
    .RGMII_RXC      (RGMII_RXC),
    .RGMII_RXD      (RGMII_RXD),
    .RGMII_RX_CTL   (RGMII_RX_CTL),
    .MDC            (MDC),
    .MDIO           (MDIO),
    .PHY_RST_N      (PHY_RST_N),
    .PHY_CLK        (PHY_CLK),

    .adc_dclk       (1'b0),
    .adc_d          (8'd0),
    .adc_reset      (),

    .led            (led)
);

endmodule
