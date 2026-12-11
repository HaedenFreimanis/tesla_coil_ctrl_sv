// Self-checking testbench for axis_packet_arbiter.
//
// Every source sends NPKT packets of random length (1..MAXLEN) with random gaps
// between beats and between packets. Each data byte is {source[1:0], per-source
// byte counter[5:0]}, so the monitor can tell which source a byte came from and
// whether any byte was dropped, duplicated or reordered.
//
// Checks:
//   - packets are never interleaved (every byte of a packet is from one source)
//   - per-source byte sequence is unbroken and packet lengths/tlast are correct
//   - the arbiter locks onto the highest-index source that is valid
//   - at most one s_axis_tready is high, and only on the locked source
//   - m_axis is AXI-Stream compliant (tvalid/tdata/tlast held while stalled)
//   - every packet from every source arrives
//
// Plusargs: +seed=<n>
`timescale 1ns/1ps

module tb_axis_packet_arbiter;

localparam int N      = 3;     // <= 4 (source id is packed into 2 bits of data)
localparam int NPKT   = 300;   // packets per source
localparam int MAXLEN = 24;    // max beats per packet

logic clk = 0;
logic arst = 1;
always #4 clk = ~clk;

logic [N-1:0][7:0] s_axis_tdata;
logic [N-1:0]      s_axis_tvalid;
logic [N-1:0]      s_axis_tlast;
logic [N-1:0]      s_axis_tready;

logic [7:0] m_axis_tdata;
logic       m_axis_tvalid;
logic       m_axis_tlast;
logic       m_axis_tready;

axis_packet_arbiter #(.N(N)) dut (.rst(arst), .*);

int errors = 0;
int cycle  = 0;
int ready_pct = 100;

// Expected packet lengths, written by the drivers, read by the monitor.
int exp_len [N][NPKT];
int pkts_started [N];
int pkts_rx      [N];

task automatic fail(input string msg);
    errors++;
    if (errors <= 20) $display("ERROR @%0t (cycle %0d): %s", $time, cycle, msg);
endtask

// ---------------------------------------------------------------- source drivers
for (genvar i = 0; i < N; i++) begin : g_src
    int       rem;    // beats left in current packet (including one on the bus)
    logic [5:0] cnt;  // per-source byte counter

    always @(posedge clk or posedge arst) begin : drv
        int r;
        logic [5:0] c;
        if (arst) begin
            s_axis_tvalid[i] <= 0;
            s_axis_tlast[i]  <= 0;
            s_axis_tdata[i]  <= '0;
            rem <= 0;
            cnt <= 0;
            pkts_started[i] = 0;
        end else begin
            r = rem;
            c = cnt;
            if (s_axis_tvalid[i] && s_axis_tready[i]) begin
                r = r - 1;
                c = c + 1;
            end
            // Bus slot is free when idle or a beat was just accepted.
            if (!s_axis_tvalid[i] || s_axis_tready[i]) begin
                if (r == 0 && pkts_started[i] < NPKT && ($urandom % 4) == 0) begin
                    r = 1 + ($urandom % MAXLEN);
                    exp_len[i][pkts_started[i]] = r;
                    pkts_started[i]++;
                end
                if (r > 0 && ($urandom % 3) != 0) begin
                    s_axis_tvalid[i] <= 1;
                    s_axis_tdata[i]  <= {2'(i), c};
                    s_axis_tlast[i]  <= (r == 1);
                end else begin
                    s_axis_tvalid[i] <= 0;
                    s_axis_tlast[i]  <= 0;
                    s_axis_tdata[i]  <= 'x;
                end
            end
            rem <= r;
            cnt <= c;
        end
    end
end

// ---------------------------------------------------------------- sink
always @(posedge clk or posedge arst) begin
    if (arst) m_axis_tready <= 0;
    else      m_axis_tready <= ($urandom % 100) < ready_pct;
end

// ---------------------------------------------------------------- monitor
logic [5:0] exp_cnt [N];
logic       in_pkt;
int         cur_src;
int         beat_in_pkt;

// For the protocol / priority checks (previous-cycle values).
logic       prev_stall;
logic [7:0] prev_tdata;
logic       prev_tlast;
logic       chk_pending;
int         chk_src;

function automatic int highest(input logic [N-1:0] v);
    int h = -1;
    for (int k = 0; k < N; k++) if (v[k]) h = k;
    return h;
endfunction

always @(posedge clk) begin : mon
    int src;
    logic [5:0] c;
    if (arst) begin
        for (int k = 0; k < N; k++) begin exp_cnt[k] = 0; pkts_rx[k] = 0; end
        in_pkt = 0;
        prev_stall = 0;
        chk_pending = 0;
    end else begin
        cycle++;

        // Priority: the source latched when the arbiter locked must be the
        // highest-index valid source in that cycle.
        if (chk_pending && dut.source !== chk_src[$bits(dut.source)-1:0])
            fail($sformatf("arbiter picked source %0d, expected %0d", dut.source, chk_src));
        chk_pending = !dut.locked && |s_axis_tvalid;
        chk_src     = highest(s_axis_tvalid);

        if ($countones(s_axis_tready) > 1)
            fail($sformatf("multiple s_axis_tready high: %b", s_axis_tready));
        if (|s_axis_tready && !dut.locked)
            fail("s_axis_tready high while not locked");
        if (m_axis_tvalid && !dut.locked)
            fail("m_axis_tvalid high while not locked");

        // AXI-Stream: once valid, must hold valid/data/last until accepted.
        if (prev_stall) begin
            if (!m_axis_tvalid)             fail("m_axis_tvalid dropped without handshake");
            else if (m_axis_tdata !== prev_tdata || m_axis_tlast !== prev_tlast)
                fail("m_axis_tdata/tlast changed while stalled");
        end
        prev_stall = m_axis_tvalid && !m_axis_tready;
        prev_tdata = m_axis_tdata;
        prev_tlast = m_axis_tlast;

        if (m_axis_tvalid && m_axis_tready) begin
            if ((^{m_axis_tdata, m_axis_tlast}) === 1'bx) begin
                fail("X on m_axis_tdata/tlast during transfer");
            end else begin
                src = m_axis_tdata[7:6];
                c   = m_axis_tdata[5:0];
                if (src >= N) fail($sformatf("bad source id %0d", src));
                else begin
                    if (!in_pkt) begin
                        in_pkt = 1;
                        cur_src = src;
                        beat_in_pkt = 0;
                    end else if (src != cur_src) begin
                        fail($sformatf("interleave: packet from %0d got byte from %0d", cur_src, src));
                    end
                    if (c !== exp_cnt[src])
                        fail($sformatf("src %0d: byte counter %0d, expected %0d", src, c, exp_cnt[src]));
                    exp_cnt[src] = c + 1;
                    beat_in_pkt++;
                    if (m_axis_tlast) begin
                        if (pkts_rx[src] >= NPKT)
                            fail($sformatf("src %0d: extra packet", src));
                        else if (beat_in_pkt != exp_len[src][pkts_rx[src]])
                            fail($sformatf("src %0d pkt %0d: %0d beats, expected %0d",
                                 src, pkts_rx[src], beat_in_pkt, exp_len[src][pkts_rx[src]]));
                        pkts_rx[src]++;
                        in_pkt = 0;
                    end
                end
            end
        end
    end
end

// ---------------------------------------------------------------- sequencing
function automatic bit all_done();
    for (int k = 0; k < N; k++) if (pkts_rx[k] < NPKT) return 0;
    return 1;
endfunction

initial begin
    int seed, s, dummy;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_axis_packet_arbiter.vcd");
        $dumpvars(0, tb_axis_packet_arbiter);
    end

    repeat (5) @(posedge clk);
    arst <= 0;

    // Cycle the sink through full speed, moderate and heavy backpressure.
    fork
        forever begin
            ready_pct = 100; repeat (3000) @(posedge clk);
            ready_pct = 50;  repeat (3000) @(posedge clk);
            ready_pct = 10;  repeat (3000) @(posedge clk);
        end
    join_none

    while (!all_done() && cycle < 500_000) @(posedge clk);
    repeat (50) @(posedge clk);

    for (int k = 0; k < N; k++) begin
        $display("source %0d: %0d/%0d packets received", k, pkts_rx[k], NPKT);
        if (pkts_rx[k] != NPKT) fail($sformatf("source %0d: missing packets", k));
    end
    if (in_pkt) fail("simulation ended mid-packet");

    if (errors == 0) $display("PASS tb_axis_packet_arbiter (seed %0d, %0d cycles)", seed, cycle);
    else             $display("FAIL tb_axis_packet_arbiter: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
