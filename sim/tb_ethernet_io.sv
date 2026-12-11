// End-to-end testbench for ethernet_io with its real wiring (PCB = 0):
//   ADC -> tx_adc_data ----------------------\
//                                             axis_packet_arbiter -> tx_manager -> MAC TX
//   MAC RX -> rx_manager -> tx_arp_response --/
//
// The Gowin MAC is replaced by sim/models/tsmac_stub.sv (same ports): its TX
// side is tsmac_tx_model, its RX outputs are driven from here. Gowin FIFOs are
// the behavioral models in sim/models.
//
// Checks every frame the MAC sends:
//   - 1280-byte ADC frames: Ethernet/IPv4/UDP header exact (incl. checksum),
//     ADC counter continuous within and across frames (nothing dropped)
//   - 60-byte ARP replies: one per ARP request for us, in order, byte exact
//   - anything else is an error; ARP requests not for us get no reply
//   - MAC TX protocol (tsmac_tx_model)
// Reports how long ARP replies wait behind ADC frames.
//
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_ethernet_io;
import ethernet_parameters_pkg::*;

localparam int HDR_BYTES  = 42;
localparam int DATA_BYTES = 1238;
localparam int ADC_BYTES  = HDR_BYTES + DATA_BYTES;

// ------------------------------------------------------------------ clocks/reset
logic clk = 0, gtx_clk = 0, rgmii_rxc = 0, adc_dclk = 0, rstn = 0;
always #10.000 clk = ~clk;                          // 50 MHz (PLL clkout0)
always #4.000  gtx_clk = ~gtx_clk;                  // 125 MHz
initial begin #1.9; forever #4.0013 rgmii_rxc = ~rgmii_rxc; end   // PHY RX clock
initial begin #3.3; forever #20.002 adc_dclk  = ~adc_dclk;  end   // 25 MS/s

logic [7:0] adc_d = 0;
always @(posedge adc_dclk) adc_d <= adc_d + 8'd1;

// ------------------------------------------------------------------ DUT
wire rgmii_txc, rgmii_tx_ctl, rgmii_mdc, phy_reset_n;
wire [3:0] rgmii_txd;
wire rgmii_mdio;

ethernet_io #(.PCB(1'b0)) dut (
    .rst(!rstn), .clk(clk), .gtx_clk(gtx_clk),
    .rgmii_txc(rgmii_txc), .rgmii_txd(rgmii_txd), .rgmii_tx_ctl(rgmii_tx_ctl),
    .rgmii_rxc(rgmii_rxc), .rgmii_rxd(4'd0), .rgmii_rx_ctl(1'b0),
    .rgmii_mdc(rgmii_mdc), .rgmii_mdio(rgmii_mdio),
    .phy_reset_n(phy_reset_n),
    .adc_dclk(adc_dclk), .adc_d(adc_d)
);

// ------------------------------------------------------------------ scoreboard
int errors = 0;
task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
endtask

// Expected ADC header (same construction as tb_tx_adc_data).
logic [7:0] exp_hdr [HDR_BYTES];
function automatic logic [15:0] ip_sum(input logic [7:0] b [HDR_BYTES]);
    logic [31:0] sum = 0;
    for (int k = 14; k < 34; k += 2) sum += {b[k], b[k+1]};
    while (sum[31:16] != 0) sum = sum[15:0] + sum[31:16];
    return sum[15:0];
endfunction
task automatic build_expected_header();
    logic [47:0] dmac = 48'hD8_BB_C1_CC_34_53;
    logic [31:0] dip  = {8'd10, 8'd0, 8'd0, 8'd114};
    logic [15:0] ip_len  = 16'(20 + 8 + DATA_BYTES);
    logic [15:0] udp_len = 16'(8 + DATA_BYTES);
    logic [15:0] csum;
    for (int k = 0; k < 6; k++) exp_hdr[k]   = dmac[47-8*k -: 8];
    for (int k = 0; k < 6; k++) exp_hdr[6+k] = SOURCE_MAC[47-8*k -: 8];
    exp_hdr[12] = 8'h08; exp_hdr[13] = 8'h00;
    exp_hdr[14] = 8'h45; exp_hdr[15] = 8'h00;
    exp_hdr[16] = ip_len[15:8]; exp_hdr[17] = ip_len[7:0];
    exp_hdr[18] = 8'h00; exp_hdr[19] = 8'h00;
    exp_hdr[20] = 8'h40; exp_hdr[21] = 8'h00;
    exp_hdr[22] = 8'd64; exp_hdr[23] = 8'd17;
    exp_hdr[24] = 8'h00; exp_hdr[25] = 8'h00;
    for (int k = 0; k < 4; k++) exp_hdr[26+k] = IPV4_ADDRESS[31-8*k -: 8];
    for (int k = 0; k < 4; k++) exp_hdr[30+k] = dip[31-8*k -: 8];
    exp_hdr[34] = 8'hC3; exp_hdr[35] = 8'h50;
    exp_hdr[36] = 8'hC3; exp_hdr[37] = 8'h50;
    exp_hdr[38] = udp_len[15:8]; exp_hdr[39] = udp_len[7:0];
    exp_hdr[40] = 8'h00; exp_hdr[41] = 8'h00;
    csum = ~ip_sum(exp_hdr);
    exp_hdr[24] = csum[15:8];
    exp_hdr[25] = csum[7:0];
endtask

// Expected ARP replies: {requester MAC, requester IP, time the request ended}.
logic [79:0] arp_exp [$];
realtime     arp_req_t [$];
realtime     arp_lat_max = 0;

function automatic logic [7:0] arp_byte(input logic [79:0] ev, input int k);
    logic [479:0] f;
    f = {ev[79:32], SOURCE_MAC, 16'h0806,
         16'h0001, 16'h0800, 8'd6, 8'd4, 16'd2,
         SOURCE_MAC, IPV4_ADDRESS,
         ev[79:32], ev[31:0],
         144'd0};
    return f[479 - 8*k -: 8];
endfunction

// ------------------------------------------------------------------ TX monitor
logic [7:0] fr [0:1599];
int nb = 0;
int adc_frames = 0, arp_replies = 0;
bit have_sample = 0;
logic [7:0] next_sample;
realtime frame_start;

task automatic check_frame();
    if (nb == ADC_BYTES && fr[12] == 8'h08 && fr[13] == 8'h00) begin
        logic [7:0] h [HDR_BYTES];
        for (int k = 0; k < HDR_BYTES; k++) begin
            h[k] = fr[k];
            if (fr[k] !== exp_hdr[k])
                fail($sformatf("ADC frame %0d header byte %0d = %02h, expected %02h", adc_frames, k, fr[k], exp_hdr[k]));
        end
        if (ip_sum(h) !== 16'hFFFF) fail($sformatf("ADC frame %0d: IPv4 checksum does not verify", adc_frames));
        for (int k = HDR_BYTES; k < ADC_BYTES; k++) begin
            if (have_sample && fr[k] !== next_sample) begin
                fail($sformatf("ADC frame %0d payload byte %0d = %02h, expected %02h (samples lost)",
                               adc_frames, k - HDR_BYTES, fr[k], next_sample));
                break;
            end
            next_sample = fr[k] + 8'd1;
            have_sample = 1;
        end
        adc_frames++;
    end else if (nb == 60 && fr[12] == 8'h08 && fr[13] == 8'h06) begin
        if (arp_exp.size() == 0) fail("ARP reply sent with no ARP request outstanding");
        else begin
            for (int k = 0; k < 60; k++)
                if (fr[k] !== arp_byte(arp_exp[0], k)) begin
                    fail($sformatf("ARP reply %0d byte %0d = %02h, expected %02h",
                                   arp_replies, k, fr[k], arp_byte(arp_exp[0], k)));
                    break;
                end
            if (frame_start - arp_req_t[0] > arp_lat_max) arp_lat_max = frame_start - arp_req_t[0];
            void'(arp_exp.pop_front());
            void'(arp_req_t.pop_front());
        end
        arp_replies++;
    end else begin
        fail($sformatf("unexpected frame: %0d bytes, ethertype %02h%02h", nb, fr[12], fr[13]));
    end
endtask

always @(posedge gtx_clk) begin
    if (rstn && dut.tx_mac_valid && dut.tx_mac_ready) begin
        if (nb == 0) frame_start = $realtime;
        if (nb < 1600) fr[nb] = dut.tx_mac_data;
        nb++;
        if (dut.tx_mac_last) begin
            check_frame();
            nb = 0;
        end
    end
end

// ------------------------------------------------------------------ RX driver
logic [7:0] rb [0:1599];
int rlen;

task automatic put(input int off, input int n, input logic [127:0] v);
    for (int k = 0; k < n; k++) rb[off + k] = v[8*(n-1-k) +: 8];
endtask

task automatic build_arp(input logic [47:0] dmac, input logic [15:0] op,
                         input logic [47:0] sha, input logic [31:0] spa, input logic [31:0] tpa);
    for (int k = 0; k < 60; k++) rb[k] = 0;
    put(0, 6, dmac); put(6, 6, sha); put(12, 2, 16'h0806);
    put(14, 2, 16'h0001); put(16, 2, 16'h0800); rb[18] = 6; rb[19] = 4;
    put(20, 2, op); put(22, 6, sha); put(28, 4, spa); put(32, 6, 48'h0); put(38, 4, tpa);
    rlen = 60;
endtask

task automatic rx_send(input logic err);
    for (int k = 0; k < rlen; k++) begin
        @(posedge rgmii_rxc);
        dut.your_instance_name.rx_valid_q <= 1;
        dut.your_instance_name.rx_data_q  <= rb[k];
        dut.your_instance_name.rx_last_q  <= (k == rlen - 1);
        dut.your_instance_name.rx_error_q <= (k == rlen - 1) && err;
    end
    @(posedge rgmii_rxc);
    dut.your_instance_name.rx_valid_q <= 0;
    dut.your_instance_name.rx_last_q  <= 0;
    dut.your_instance_name.rx_error_q <= 0;
    repeat (20) @(posedge rgmii_rxc);
endtask

// ------------------------------------------------------------------ sequence
initial begin
    int seed, s, dummy, nreq, nother, k;
    logic [47:0] sha;
    logic [31:0] spa;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_ethernet_io.vcd");
        $dumpvars(0, tb_ethernet_io);
    end
    build_expected_header();

    repeat (20) @(posedge clk);
    @(negedge clk) rstn = 1;

    // Let ADC frames get going, then mix in ARP traffic.
    while (adc_frames < 3) @(posedge clk);
    $display("[%0t] ADC frames flowing; sending ARP traffic", $time);

    nreq = 0; nother = 0;
    for (int i = 0; i < 60; i++) begin
        sha = {16'h0200, $urandom};
        spa = $urandom;
        k = $urandom % 6;
        case (k)
            0: build_arp(48'hFFFF_FFFF_FFFF, 16'd1, sha, spa, {8'd10, 8'd0, 8'd0, 8'd99}); // not our IP
            1: build_arp(48'hFFFF_FFFF_FFFF, 16'd2, sha, spa, IPV4_ADDRESS);              // a reply
            default: build_arp(k == 2 ? SOURCE_MAC : 48'hFFFF_FFFF_FFFF, 16'd1, sha, spa, IPV4_ADDRESS);
        endcase
        if (k >= 2) begin
            arp_exp.push_back({sha, spa});
            nreq++;
        end else nother++;
        rx_send(0);
        if (k >= 2) arp_req_t.push_back($realtime);
        // Mostly spread out, sometimes back to back.
        if ($urandom % 4 != 0) repeat ($urandom % 3000) @(posedge rgmii_rxc);
    end

    // Wait for the last replies (an ARP reply can wait behind one ADC frame).
    for (int t = 0; t < 20000 && arp_exp.size() != 0; t++) @(posedge clk);
    repeat (2000) @(posedge clk);

    if (arp_exp.size() != 0) fail($sformatf("%0d ARP requests never got a reply", arp_exp.size()));
    if (adc_frames < 10)     fail($sformatf("only %0d ADC frames sent", adc_frames));
    errors += dut.your_instance_name.tx.errors;

    $display("%0d ADC frames, %0d ARP replies for %0d requests (%0d other ARP frames ignored)",
             adc_frames, arp_replies, nreq, nother);
    $display("longest wait from ARP request to reply: %0.1f us", arp_lat_max / 1000.0);
    if (errors == 0) $display("PASS tb_ethernet_io (seed %0d)", seed);
    else             $display("FAIL tb_ethernet_io: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
