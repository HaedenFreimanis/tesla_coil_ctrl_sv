// ===== BOARD SWITCH =====
// Tang Mega 138K dock:   Top Module = top_dock, enable constraints/dock.cst + dock.sdc,
//                        disable constraints/pcb.cst + pcb.sdc
// FPGA_ControllerV2 PCB: Top Module = top_pcb,  enable constraints/pcb.cst + pcb.sdc,
//                        disable constraints/dock.cst + dock.sdc
// (Project > Configuration > Synthesize > Top Module; enable/disable files in the Design tab.)
//
// PCB version: real ADC3908S025 input, RGMII TXC delayed through DLLDLY,
// PHY has its own crystal (no PHY_CLK), active-high buttons.
module top_pcb (
    input   logic       board_clk_50m,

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

    // All buttons active high
    input   logic       user_button0,   // unused
    input   logic       user_button1,   // reset
    input   logic       user_button2,   // unused

    output  logic [5:0] led,

    input   logic       adc_dclk,
    input   logic [7:0] adc_d,
    output  logic       adc_reset
);

tesla_coil_core #(
    .PCB(1'b1)
) u_core (
    .board_clk_50m  (board_clk_50m),
    .reset_button_n (~user_button1),

    .RGMII_TXC      (RGMII_TXC),
    .RGMII_TXD      (RGMII_TXD),
    .RGMII_TX_CTL   (RGMII_TX_CTL),
    .RGMII_RXC      (RGMII_RXC),
    .RGMII_RXD      (RGMII_RXD),
    .RGMII_RX_CTL   (RGMII_RX_CTL),
    .MDC            (MDC),
    .MDIO           (MDIO),
    .PHY_RST_N      (PHY_RST_N),
    .PHY_CLK        (),             // PCB PHY has its own 25 MHz crystal

    .adc_dclk       (adc_dclk),
    .adc_d          (adc_d),
    .adc_reset      (adc_reset),

    .led            (led)
);

endmodule
