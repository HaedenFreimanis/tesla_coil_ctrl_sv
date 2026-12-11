// Self-checking testbench for tx_adc_data.
//
// adc_clk (25 MHz) writes an incrementing 8-bit counter into the ADC FIFO; clk
// (125 MHz, unrelated phase) drains it through tx_adc_data into a sink with
// random tready. Every frame is captured and checked:
//   - exactly HDR_BYTES + DATA_BYTES bytes, tlast on the last byte only
//   - header bytes match an independently built Ethernet/IPv4/UDP header
//   - IPv4 header checksum verifies (and matches the TB's own computation)
//   - payload is the ADC counter with no dropped/repeated samples, within a
//     frame and across frames (except while backpressure overflows the FIFO)
//   - m_axis is AXI-Stream compliant and never X while valid
//
// Works with either sim/models/adc_fifo_model.sv or the real Gowin netlist.
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_tx_adc_data;
import ethernet_parameters_pkg::*;

localparam int HDR_BYTES   = 42;
localparam int DATA_BYTES  = 1238;
localparam int FRAME_BYTES = HDR_BYTES + DATA_BYTES;

// ------------------------------------------------------------------ clocks/reset
logic clk = 0, adc_clk = 0, arst = 1;
always #4.000 clk = ~clk;          // 125 MHz
initial begin
    #3.3;
    forever #20.002 adc_clk = ~adc_clk;  // ~25 MHz, drifts against clk
end

// ------------------------------------------------------------------ DUT
logic [7:0] m_axis_tdata;
logic       m_axis_tvalid, m_axis_tlast, m_axis_tready;
logic [7:0] adc_data;

tx_adc_data dut (
    .clk, .rst(arst),
    .m_axis_tdata, .m_axis_tvalid, .m_axis_tlast, .m_axis_tready,
    .adc_clk, .adc_data
);

// The FIFO is written every adc_clk, so a free-running counter makes every
// sample identifiable (mod 256).
always @(posedge adc_clk or posedge arst) begin
    if (arst) adc_data <= 8'd0;
    else      adc_data <= adc_data + 8'd1;
end

// ------------------------------------------------------------------ sink
int ready_pct = 100;
always @(posedge clk or posedge arst) begin
    if (arst) m_axis_tready <= 0;
    else      m_axis_tready <= ($urandom % 100) < ready_pct;
end

// ------------------------------------------------------------------ expected header
logic [7:0] exp_hdr [HDR_BYTES];
logic [15:0] exp_csum;

function automatic logic [15:0] ip_checksum(input logic [7:0] b [HDR_BYTES]);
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
    for (int k = 0; k < 6; k++) exp_hdr[k]     = dmac[47-8*k -: 8];
    for (int k = 0; k < 6; k++) exp_hdr[6+k]   = SOURCE_MAC[47-8*k -: 8];
    exp_hdr[12] = 8'h08; exp_hdr[13] = 8'h00;          // ethertype IPv4
    exp_hdr[14] = 8'h45; exp_hdr[15] = 8'h00;          // v4, IHL 5, DSCP/ECN 0
    exp_hdr[16] = ip_len[15:8]; exp_hdr[17] = ip_len[7:0];
    exp_hdr[18] = 8'h00; exp_hdr[19] = 8'h00;          // identification
    exp_hdr[20] = 8'h40; exp_hdr[21] = 8'h00;          // DF, offset 0
    exp_hdr[22] = 8'd64; exp_hdr[23] = 8'd17;          // TTL, UDP
    exp_hdr[24] = 8'h00; exp_hdr[25] = 8'h00;          // checksum (filled below)
    for (int k = 0; k < 4; k++) exp_hdr[26+k] = IPV4_ADDRESS[31-8*k -: 8];
    for (int k = 0; k < 4; k++) exp_hdr[30+k] = dip[31-8*k -: 8];
    exp_hdr[34] = 8'hC3; exp_hdr[35] = 8'h50;          // src port 50000
    exp_hdr[36] = 8'hC3; exp_hdr[37] = 8'h50;          // dst port 50000
    exp_hdr[38] = udp_len[15:8]; exp_hdr[39] = udp_len[7:0];
    exp_hdr[40] = 8'h00; exp_hdr[41] = 8'h00;          // UDP checksum unused
    exp_csum = ~ip_checksum(exp_hdr);
    exp_hdr[24] = exp_csum[15:8];
    exp_hdr[25] = exp_csum[7:0];
endtask

// ------------------------------------------------------------------ monitor
int errors = 0;
int cycle  = 0;
int frames = 0;
int nbytes = 0;
int last_frame_cycle = 0;
int gaps_relaxed = 0;
logic [7:0] frame [FRAME_BYTES];

// Payload continuity: strict when 1. While the FIFO may be overflowing it is
// 0, and the expected value re-syncs to whatever arrives.
logic       strict = 1;
logic       have_exp;
logic [7:0] exp_sample;

logic       prev_stall;
logic [7:0] prev_tdata;
logic       prev_tlast;

task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t frame %0d byte %0d: %s", $time, frames, nbytes, msg);
endtask

task automatic check_frame();
    logic [15:0] csum;
    logic [7:0]  hdr [HDR_BYTES];
    for (int k = 0; k < HDR_BYTES; k++) hdr[k] = frame[k];
    for (int k = 0; k < HDR_BYTES; k++)
        if (hdr[k] !== exp_hdr[k])
            fail($sformatf("header byte %0d = %02h, expected %02h", k, hdr[k], exp_hdr[k]));
    csum = ip_checksum(hdr);
    if (csum !== 16'hFFFF)
        fail($sformatf("IPv4 header checksum does not verify (sum %04h)", csum));
endtask

always @(posedge clk) begin : mon
    if (arst) begin
        nbytes = 0;
        have_exp = 0;
        prev_stall = 0;
    end else begin
        cycle++;

        if (prev_stall) begin
            if (!m_axis_tvalid) fail("m_axis_tvalid dropped without handshake");
            else if (m_axis_tdata !== prev_tdata || m_axis_tlast !== prev_tlast)
                fail("m_axis_tdata/tlast changed while stalled");
        end
        prev_stall = m_axis_tvalid && !m_axis_tready;
        prev_tdata = m_axis_tdata;
        prev_tlast = m_axis_tlast;

        if (m_axis_tvalid && (^{m_axis_tdata, m_axis_tlast}) === 1'bx)
            fail("X on m_axis_tdata/tlast while tvalid");

        if (m_axis_tvalid && m_axis_tready) begin
            if (nbytes < FRAME_BYTES) frame[nbytes] = m_axis_tdata;

            // payload continuity
            if (nbytes >= HDR_BYTES && nbytes < FRAME_BYTES) begin
                if (have_exp && m_axis_tdata !== exp_sample) begin
                    if (strict) fail($sformatf("payload %02h, expected %02h", m_axis_tdata, exp_sample));
                    else        gaps_relaxed++;
                end
                exp_sample = m_axis_tdata + 8'd1;
                have_exp   = 1;
            end

            nbytes++;
            if (nbytes == FRAME_BYTES + 1)
                fail("frame longer than expected (no tlast)");

            if (m_axis_tlast) begin
                if (nbytes != FRAME_BYTES)
                    fail($sformatf("tlast after %0d bytes, expected %0d", nbytes, FRAME_BYTES));
                else
                    check_frame();
                frames++;
                nbytes = 0;
                last_frame_cycle = cycle;
            end
        end
    end
end

// ------------------------------------------------------------------ sequencing
task automatic run_frames(input int n, input int pct, input logic strict_mode);
    int target = frames + n;
    ready_pct = pct;
    strict    = strict_mode;
    if (strict_mode) $display("[%0t] %0d frames at tready %0d%% (strict continuity)", $time, n, pct);
    else             $display("[%0t] %0d frames at tready %0d%% (relaxed continuity)", $time, n, pct);
    while (frames < target) begin
        @(posedge clk);
        if (cycle - last_frame_cycle > 200_000) begin
            fail("timeout: no frame completed in 200k cycles");
            return;
        end
    end
endtask

initial begin
    int seed, s, dummy;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_tx_adc_data.vcd");
        $dumpvars(0, tb_tx_adc_data);
    end

    build_expected_header();
    $display("expected IPv4 header checksum: %04h", exp_csum);

    repeat (10) @(posedge clk);
    @(negedge clk) arst = 0;

    run_frames(5, 100, 1);
    run_frames(5,  70, 1);
    run_frames(5,  40, 1);   // still above the ~21% needed to keep up with the ADC
    run_frames(3,   5, 0);   // FIFO overflows: samples get dropped, framing must survive
    run_frames(4, 100, 0);   // drain the stale FIFO contents
    run_frames(5, 100, 1);   // back to gap-free

    repeat (20) @(posedge clk);
    if (nbytes != 0) fail("simulation ended mid-frame");

    $display("%0d frames, %0d payload gaps seen while overflowing (expected > 0)", frames, gaps_relaxed);
    if (gaps_relaxed == 0) fail("overflow phase did not drop any samples; backpressure test is not exercising anything");

    if (errors == 0) $display("PASS tb_tx_adc_data (seed %0d, %0d cycles)", seed, cycle);
    else             $display("FAIL tb_tx_adc_data: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
