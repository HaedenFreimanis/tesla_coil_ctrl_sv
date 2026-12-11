// Self-checking testbench for rx_manager. A model of the Gowin TSMAC RX user
// interface (IPUG538 section 2.3.1) sends frames on rx_mac_clk (125 MHz); a
// reader on clk (50 MHz) pops ARP events from the FWFT event FIFO. Uses the
// real rx_arp_event_fifo netlist (Icarus).
//
// MAC RX model: rx_mac_valid high on every byte at 1000 Mbps, one cycle in ten
// at 100 Mbps (Figure 2-7); rx_mac_last with the last byte; rx_mac_error only
// meaningful with last. FCS is not forwarded, so frames are 60..1514 bytes.
//
// The testbench decides for itself which frames are ARP requests for us and
// expects exactly those events, in order, with the right {sender MAC, IP}.
//
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_rx_manager;
import ethernet_parameters_pkg::*;

// ------------------------------------------------------------------ clocks/reset
logic clk = 0, rx_mac_clk = 0, arst = 1;
bit   rx_clk_run = 1;                         // 0 stops rx_mac_clk (low), like a PHY held in reset
always #10.000 clk = ~clk;                    // 50 MHz
initial begin
    #2.3;
    forever begin                             // ~125 MHz, drifts against clk
        #4.0009;
        if (rx_clk_run || rx_mac_clk) rx_mac_clk = ~rx_mac_clk;
    end
end

// ------------------------------------------------------------------ DUT
logic [7:0] rx_mac_data = 0;
logic       rx_mac_valid = 0, rx_mac_last = 0, rx_mac_error = 0;

wire [79:0] arp_event_data;
wire        arp_event_fifo_empty;
wire        arp_event_fifo_rd_en;

rx_manager dut (
    .clk(clk), .rst(arst),
    .arp_event_data(arp_event_data),
    .arp_event_fifo_empty(arp_event_fifo_empty),
    .arp_event_fifo_rd_en(arp_event_fifo_rd_en),
    .rx_mac_clk(rx_mac_clk), .rx_mac_data(rx_mac_data),
    .rx_mac_valid(rx_mac_valid), .rx_mac_last(rx_mac_last), .rx_mac_error(rx_mac_error)
);

// ------------------------------------------------------------------ scoreboard
int errors = 0;
task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
endtask

logic [79:0] exp_q [$];
int events = 0;

// Reader: pop whenever the FWFT FIFO shows a word.
assign arp_event_fifo_rd_en = !arst && !arp_event_fifo_empty;

always @(posedge clk) begin
    if (arp_event_fifo_rd_en) begin
        events++;
        if (exp_q.size() == 0)
            fail($sformatf("unexpected ARP event %h", arp_event_data));
        else begin
            if (arp_event_data !== exp_q[0])
                fail($sformatf("ARP event %h, expected %h", arp_event_data, exp_q[0]));
            void'(exp_q.pop_front());
        end
    end
end

// ------------------------------------------------------------------ frames
logic [7:0] fb [0:1599];
int         flen;
int         ready_period = 1;   // 1 = 1000 Mbps, 10 = 100 Mbps
int         frames_sent = 0;

task automatic put(input int off, input int nbytes, input logic [127:0] v);
    for (int k = 0; k < nbytes; k++) fb[off + k] = v[8*(nbytes-1-k) +: 8];
endtask

// Fill fb[0..len-1] with an ARP frame (zero padded).
task automatic build_arp(input logic [47:0] dmac, input logic [15:0] etype, input logic [15:0] op,
                         input logic [47:0] sha, input logic [31:0] spa, input logic [31:0] tpa,
                         input int len);
    for (int k = 0; k < len; k++) fb[k] = 0;
    put(0, 6, dmac);
    put(6, 6, sha);
    put(12, 2, etype);
    put(14, 2, 16'h0001);       // htype Ethernet
    put(16, 2, 16'h0800);       // ptype IPv4
    fb[18] = 8'd6;
    fb[19] = 8'd4;
    put(20, 2, op);
    put(22, 6, sha);
    put(28, 4, spa);
    put(32, 6, 48'h0);          // tha
    put(38, 4, tpa);
    flen = len;
endtask

// Drive fb[0..flen-1] through the MAC RX interface, then an IFG.
task automatic send(input logic err);
    int k, ph;
    k  = 0;
    ph = 0;
    while (k < flen) begin
        @(posedge rx_mac_clk);
        if (ph == 0) begin
            rx_mac_valid <= 1;
            rx_mac_data  <= fb[k];
            rx_mac_last  <= (k == flen - 1);
            rx_mac_error <= (k == flen - 1) && err;
            k++;
        end else begin
            rx_mac_valid <= 0;
            rx_mac_last  <= 0;
            rx_mac_error <= 0;
            rx_mac_data  <= 8'hxx;
        end
        ph = (ph + 1) % ready_period;
    end
    @(posedge rx_mac_clk);
    rx_mac_valid <= 0;
    rx_mac_last  <= 0;
    rx_mac_error <= 0;
    rx_mac_data  <= 8'hxx;
    repeat (20 * ready_period) @(posedge rx_mac_clk);   // preamble + IFG
    frames_sent++;
endtask

// Single-byte frame (Reception under Ethernet Cable Abnormality).
task automatic send_runt();
    @(posedge rx_mac_clk);
    rx_mac_valid <= 1; rx_mac_last <= 1; rx_mac_error <= 1; rx_mac_data <= 8'h55;
    @(posedge rx_mac_clk);
    rx_mac_valid <= 0; rx_mac_last <= 0; rx_mac_error <= 0; rx_mac_data <= 8'hxx;
    repeat (20) @(posedge rx_mac_clk);
    frames_sent++;
endtask

localparam logic [47:0] BCAST = 48'hFF_FF_FF_FF_FF_FF;
localparam logic [47:0] HOST  = 48'hD8_BB_C1_CC_34_53;
localparam logic [31:0] HOSTIP = {8'd10, 8'd0, 8'd0, 8'd114};

task automatic expect_event(input logic [47:0] sha, input logic [31:0] spa);
    exp_q.push_back({sha, spa});
endtask

// Wait until the reader has drained everything, then check nothing is missing.
task automatic settle(input string name);
    repeat (200) @(posedge clk);
    if (exp_q.size() != 0) begin
        fail($sformatf("%s: %0d expected ARP event(s) never came out", name, exp_q.size()));
        exp_q.delete();
    end
endtask

task automatic directed(input string name, input logic [47:0] dmac, input logic [15:0] etype,
                        input logic [15:0] op, input logic [31:0] tpa, input int len,
                        input logic err, input bit want);
    logic [47:0] sha;
    logic [31:0] spa;
    sha = {16'h0200, $urandom};
    spa = $urandom;
    build_arp(dmac, etype, op, sha, spa, tpa, len);
    if (want) expect_event(sha, spa);
    send(err);
    settle(name);
    $display("    %-44s %s", name, want ? "-> event" : "-> ignored");
endtask

initial begin
    int seed, s, dummy, nexp, len, kind;
    logic [47:0] sha, dmac;
    logic [31:0] spa, tpa;
    logic [15:0] op;
    logic err;
    bit want;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_rx_manager.vcd");
        $dumpvars(0, tb_rx_manager);
    end

    repeat (10) @(posedge clk);
    @(negedge clk) arst = 0;
    repeat (20) @(posedge clk);

    $display("[%0t] directed frames, 1000 Mbps", $time);
    directed("broadcast ARP request for us",      BCAST,      16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 1);
    directed("unicast ARP request to our MAC",    SOURCE_MAC, 16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 1);
    directed("ARP request for another IP",        BCAST,      16'h0806, 16'd1, HOSTIP,       60, 0, 0);
    directed("ARP reply (op 2)",                  BCAST,      16'h0806, 16'd2, IPV4_ADDRESS, 60, 0, 0);
    directed("ARP request to another MAC",        HOST,       16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 0);
    directed("IPv4 ethertype",                    BCAST,      16'h0800, 16'd1, IPV4_ADDRESS, 60, 0, 0);
    directed("ARP request with rx_mac_error",     BCAST,      16'h0806, 16'd1, IPV4_ADDRESS, 60, 1, 0);
    send_runt();
    directed("ARP request right after a 1-byte frame", BCAST, 16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 1);
    directed("ARP request padded to 64 bytes",    BCAST,      16'h0806, 16'd1, IPV4_ADDRESS, 64, 0, 1);

    // Long frames: bytes past the header must not touch it.
    begin
        logic [47:0] sha2;
        logic [31:0] spa2;
        // A real ARP request, padded to 300 bytes, junk from byte 256 on.
        sha = {16'h0200, $urandom}; spa = $urandom;
        build_arp(BCAST, 16'h0806, 16'd1, sha, spa, IPV4_ADDRESS, 300);
        for (int k = 256; k < 300; k++) fb[k] = 8'hA5;
        expect_event(sha, spa);
        send(0);
        settle("ARP request padded to 300 bytes");
        $display("    %-44s -> event", "ARP request padded to 300 bytes");

        // A 1000-byte IPv4 frame whose bytes 768..827 look like an ARP request for us.
        // (An 8-bit byte counter wraps every 256 bytes; 768..827 is the last window of a 1000-byte frame.)
        sha2 = {16'h0200, $urandom}; spa2 = $urandom;
        build_arp(BCAST, 16'h0806, 16'd1, sha2, spa2, IPV4_ADDRESS, 60);
        for (int k = 0; k < 60; k++) fb[768 + k] = fb[k];
        for (int k = 0; k < 60; k++) fb[k] = 8'h00;
        put(0, 6, SOURCE_MAC); put(6, 6, HOST); put(12, 2, 16'h0800);
        for (int k = 60; k < 768; k++) fb[k] = 8'(k);
        for (int k = 828; k < 1000; k++) fb[k] = 8'(k);
        flen = 1000;
        send(0);
        settle("1000B IPv4 frame, ARP lookalike at byte 768");
        $display("    %-44s -> ignored", "1000B IPv4 frame, ARP lookalike at byte 768");
    end

    // Reset while rx_mac_clk is stopped (PHY held in reset), in the middle of a
    // frame: the RX logic must still come out of reset clean, so the next ARP
    // request is seen. With a plain synchronous reset in the rx_mac_clk domain
    // the half frame would still be in progress and corrupt the next header.
    begin
        build_arp(BCAST, 16'h0806, 16'd1, 48'h0200_1111_2222, 32'h0A00_0001, IPV4_ADDRESS, 60);
        for (int k = 0; k < 30; k++) begin
            @(posedge rx_mac_clk);
            rx_mac_valid <= 1; rx_mac_data <= fb[k]; rx_mac_last <= 0; rx_mac_error <= 0;
        end
        @(posedge rx_mac_clk);
        rx_mac_valid <= 0;
        rx_clk_run = 0;                 // PHY goes into reset: RXC stops
        repeat (5) @(posedge clk);
        arst = 1;
        repeat (20) @(posedge clk);
        arst = 0;
        repeat (20) @(posedge clk);
        rx_clk_run = 1;                 // PHY back out of reset after the logic
        repeat (5) @(posedge rx_mac_clk);
    end
    directed("ARP request after reset with RXC stopped", BCAST, 16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 1);

    $display("[%0t] directed frames, 100 Mbps", $time);
    ready_period = 10;
    directed("broadcast ARP request for us",      BCAST,      16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 1);
    directed("ARP request with rx_mac_error",     BCAST,      16'h0806, 16'd1, IPV4_ADDRESS, 60, 1, 0);
    directed("unicast ARP request to our MAC",    SOURCE_MAC, 16'h0806, 16'd1, IPV4_ADDRESS, 60, 0, 1);

    $display("[%0t] 300 random frames, mixed speeds, minimum IFG", $time);
    nexp = 0;
    for (int i = 0; i < 300; i++) begin
        ready_period = ($urandom % 4 == 0) ? 10 : 1;
        kind = $urandom % 8;
        dmac = (kind == 0) ? HOST : (kind < 4 ? BCAST : SOURCE_MAC);
        op   = ($urandom % 6 == 0) ? 16'd2 : 16'd1;
        tpa  = ($urandom % 5 == 0) ? HOSTIP : IPV4_ADDRESS;
        err  = ($urandom % 8 == 0);
        len  = ($urandom % 3 == 0) ? 60 + $urandom % 1455 : 60;
        sha  = {16'h0200, $urandom};
        spa  = $urandom;
        build_arp(dmac, 16'h0806, op, sha, spa, tpa, len);
        if (len > 60) for (int k = 60; k < len; k++) fb[k] = $urandom;
        want = (dmac != HOST) && op == 1 && tpa == IPV4_ADDRESS && !err;
        if (want) begin expect_event(sha, spa); nexp++; end
        send(err);
    end
    settle("random frames");
    $display("    %0d of 300 random frames were ARP requests for us", nexp);

    $display("%0d frames sent, %0d ARP events", frames_sent, events);
    if (errors == 0) $display("PASS tb_rx_manager (seed %0d)", seed);
    else             $display("FAIL tb_rx_manager: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
