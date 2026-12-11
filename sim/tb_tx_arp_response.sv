// Self-checking testbench for tx_arp_response. ARP events are written into the
// (behavioral) rx_arp_event_fifo on a 125 MHz "rx_mac_clk", the way rx_manager
// does; tx_arp_response pops them on clk (50 MHz) and streams 60-byte ARP
// replies into a sink with random tready. Checks:
//   - one reply per event, in order, every byte exactly as RFC 826 expects
//   - 60 bytes, tlast on the last byte only
//   - AXI-Stream: tvalid/tdata/tlast held while stalled, no X while tvalid
//   - each event is popped exactly once (FIFO empty at the end)
//
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_tx_arp_response;
import ethernet_parameters_pkg::*;

logic clk = 0, wclk = 0, arst = 1;
always #10.000 clk = ~clk;              // 50 MHz
initial begin
    #3.1;
    forever #4.0011 wclk = ~wclk;       // ~125 MHz
end

// ------------------------------------------------------------------ DUT
logic [79:0] wdata;
logic        wen = 0;
wire  [79:0] arp_event_data;
wire         arp_event_fifo_empty, arp_event_fifo_rd_en, evt_full;

rx_arp_event_fifo evt (
    .Data(wdata), .Reset(arst), .WrClk(wclk), .RdClk(clk),
    .WrEn(wen), .RdEn(arp_event_fifo_rd_en),
    .Q(arp_event_data), .Empty(arp_event_fifo_empty), .Full(evt_full)
);

wire [7:0] m_axis_tdata;
wire       m_axis_tvalid, m_axis_tlast;
logic      m_axis_tready = 0;

tx_arp_response dut (
    .clk(clk), .rst(arst),
    .arp_event_data(arp_event_data),
    .arp_event_fifo_empty(arp_event_fifo_empty),
    .arp_event_fifo_rd_en(arp_event_fifo_rd_en),
    .m_axis_tdata(m_axis_tdata), .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tlast(m_axis_tlast), .m_axis_tready(m_axis_tready)
);

// ------------------------------------------------------------------ scoreboard
int errors = 0;
task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
endtask

logic [79:0] exp_q [$];
int replies = 0, pops = 0;

function automatic logic [7:0] exp_byte(input logic [79:0] ev, input int k);
    logic [479:0] f;
    f = {ev[79:32], SOURCE_MAC, 16'h0806,           // Ethernet: dest = requester
         16'h0001, 16'h0800, 8'd6, 8'd4, 16'd2,     // ARP reply
         SOURCE_MAC, IPV4_ADDRESS,                  // sender = us
         ev[79:32], ev[31:0],                       // target = requester
         144'd0};                                   // padding to 60 bytes
    return f[479 - 8*k -: 8];
endfunction

int ready_pct = 100;
int nb = 0;
bit frame_bad = 0;
logic       prev_stall = 0;
logic [7:0] prev_tdata;
logic       prev_tlast;

always @(posedge clk) begin
    if (!arst) begin
        if (arp_event_fifo_rd_en) begin
            pops++;
            if (arp_event_fifo_empty) fail("arp_event_fifo_rd_en while the FIFO is empty");
        end

        if (prev_stall) begin
            if (!m_axis_tvalid) fail("tvalid dropped without a handshake");
            else if (m_axis_tdata !== prev_tdata || m_axis_tlast !== prev_tlast)
                fail("tdata/tlast changed while stalled");
        end
        prev_stall = m_axis_tvalid && !m_axis_tready;
        prev_tdata = m_axis_tdata;
        prev_tlast = m_axis_tlast;

        if (m_axis_tvalid && (^{m_axis_tdata, m_axis_tlast}) === 1'bx) fail("X on tdata/tlast while tvalid");

        if (m_axis_tvalid && m_axis_tready) begin
            if (exp_q.size() == 0) begin
                if (!frame_bad) fail("reply byte with no ARP event outstanding");
                frame_bad = 1;
            end else if (nb < 60 && m_axis_tdata !== exp_byte(exp_q[0], nb)) begin
                if (!frame_bad)
                    fail($sformatf("reply %0d byte %0d = %02h, expected %02h",
                                   replies, nb, m_axis_tdata, exp_byte(exp_q[0], nb)));
                frame_bad = 1;
            end
            if (m_axis_tlast != (nb == 59)) begin
                if (!frame_bad) fail($sformatf("reply %0d: tlast=%b on byte %0d", replies, m_axis_tlast, nb));
                frame_bad = 1;
            end
            nb++;
            if (m_axis_tlast) begin
                if (exp_q.size() != 0) void'(exp_q.pop_front());
                replies++;
                nb = 0;
                frame_bad = 0;
            end
        end
        m_axis_tready <= ($urandom % 100) < ready_pct;
    end
end

// ------------------------------------------------------------------ stimulus
int sent = 0;
task automatic send_event();
    logic [79:0] ev;
    ev = {16'h0200, $urandom, $urandom};
    while (evt_full) @(posedge wclk);
    @(posedge wclk);
    wdata <= ev;
    wen   <= 1;
    exp_q.push_back(ev);
    sent++;
    @(posedge wclk);
    wen   <= 0;
endtask

task automatic wait_done(input int max_cycles);
    int n = 0;
    while ((exp_q.size() != 0 || nb != 0) && n < max_cycles) begin @(posedge clk); n++; end
    if (exp_q.size() != 0) fail($sformatf("timeout with %0d replies outstanding", exp_q.size()));
endtask

initial begin
    int seed, s, dummy;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_tx_arp_response.vcd");
        $dumpvars(0, tb_tx_arp_response);
    end

    repeat (10) @(posedge clk);
    @(negedge clk) arst = 0;
    repeat (10) @(posedge clk);

    $display("[%0t] single events, tready 100%%", $time);
    for (int i = 0; i < 5; i++) begin send_event(); wait_done(2000); end

    $display("[%0t] single events, tready 30%%", $time);
    ready_pct = 30;
    for (int i = 0; i < 5; i++) begin send_event(); wait_done(5000); end

    $display("[%0t] bursts of 8 events (FIFO depth), random tready", $time);
    for (int b = 0; b < 10; b++) begin
        ready_pct = 20 + $urandom % 81;
        for (int i = 0; i < 8; i++) send_event();
        wait_done(20000);
    end

    $display("[%0t] events while replies are streaming", $time);
    ready_pct = 60;
    for (int i = 0; i < 100; i++) begin
        send_event();
        repeat ($urandom % 150) @(posedge wclk);
    end
    wait_done(50000);

    repeat (50) @(posedge clk);
    if (!arp_event_fifo_empty) fail("event FIFO not empty at the end");
    if (pops != sent)          fail($sformatf("%0d events written, %0d popped", sent, pops));

    $display("%0d events, %0d replies, %0d pops", sent, replies, pops);
    if (errors == 0) $display("PASS tb_tx_arp_response (seed %0d)", seed);
    else             $display("FAIL tb_tx_arp_response: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
