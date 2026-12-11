// fifo_reg_to_fwft in front of the real packet_buffer_fifo IP (Gowin post-PnR
// netlist packet_buffer_fifo.vo + prim_sim.v, Icarus only). The IP is
// Standard FIFO, Output Registers Selected, not controlled by RdEn.
//
// Checks, using a scoreboard of accepted writes:
//   - the IP's RdEn -> Q latency really is the wrapper's LAT (measured on the
//     first read after reset, then every landed word is checked in order)
//   - first-word-fall-through: whenever !empty, dout is the oldest unread word
//   - every word comes out once, in order; rd_en while empty is ignored
//   - the landing buffer never overflows (count/used <= DEPTH)
//   - full throughput: rd_en never sees empty while the IP plainly has data
//     (strictly: with writes stopped and settled, no bubble until drained)
// Reports the IP depth, throughput, and first-word latency through both.
//
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_fifo_reg_to_fwft;

localparam int W   = 9;
localparam int LAT = 2;

logic WrClk = 0, RdClk = 0, arst = 1;
always #4.000 RdClk = ~RdClk;          // 125 MHz
initial begin
    #1.3;
    forever #4.0013 WrClk = ~WrClk;    // ~125 MHz, drifting against RdClk
end

// ---------------------------------------------------------------- DUT
logic [W-1:0] Data;
logic         WrEn;
wire  [12:0]  Wnum, Rnum;
wire  [W-1:0] fifo_q;
wire          fifo_rden, fifo_empty, Full;

packet_buffer_fifo ip (
    .Data(Data), .Reset(arst), .WrClk(WrClk), .RdClk(RdClk),
    .WrEn(WrEn), .RdEn(fifo_rden), .Wnum(Wnum), .Rnum(Rnum),
    .Q(fifo_q), .Empty(fifo_empty), .Full(Full)
);

wire  [W-1:0] dout;
wire          empty;
logic         rd_en;

fifo_reg_to_fwft #(.W(W), .LAT(LAT)) u (
    .clk(RdClk), .rst(arst),
    .fifo_rden(fifo_rden), .fifo_empty(fifo_empty), .fifo_q(fifo_q),
    .dout(dout), .empty(empty), .rd_en(rd_en)
);

localparam int DEPTH = LAT + 2;   // the wrapper's default

// ---------------------------------------------------------------- state
int errors = 0;
int wr_pct = 100;     // chance WrEn is high on a WrClk cycle
int rd_pct = 0;       // chance rd_en is high on a RdClk cycle
bit strict = 0;       // writes stopped and settled: no bubbles until drained

logic [W-1:0] sb [$];     // accepted, not yet popped from the wrapper
logic [W-1:0] wr_log [$]; // every accepted write, in order
int writes = 0, pops = 0, landed = 0, max_held = 0;
int rd_cycles = 0, rd_bubbles = 0;   // rd_en cycles / of those, empty with data in the IP

task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t: %s (occupancy %0d)", $time, msg, sb.size());
endtask

// ---------------------------------------------------------------- write side
always @(posedge WrClk) begin
    if (arst) begin
        WrEn <= 0;
        Data <= 9'h0A5;
    end else begin
        if (WrEn && !Full) begin
            sb.push_back(Data);
            wr_log.push_back(Data);
            writes++;
        end
        if (sb.size() > max_held) max_held = sb.size();
        WrEn <= ($urandom % 100) < wr_pct;
        Data <= Data + 9'd37;   // odd step: walks all 512 values
    end
end

// ---------------------------------------------------------------- read side
int meas_lat = -1, lat_count = -1;   // RdEn -> Q latency of the first read

always @(posedge RdClk) begin
    if (arst) begin
        rd_en <= 0;
    end else begin
        if ((^{empty, fifo_empty, fifo_rden}) === 1'bx) fail("X on empty/fifo_empty/fifo_rden");

        // IP latency, measured on the very first read.
        if (lat_count < 0 && meas_lat < 0 && fifo_rden) lat_count = 0;
        else if (lat_count >= 0) begin
            lat_count++;
            if (fifo_q === wr_log[0]) begin
                meas_lat  = lat_count;
                lat_count = -1;
                if (meas_lat != LAT)
                    fail($sformatf("IP RdEn->Q latency is %0d, wrapper assumes LAT=%0d", meas_lat, LAT));
            end else if (lat_count > 8) begin
                fail("first word never appeared on the IP's Q");
                lat_count = -1;
                meas_lat  = 0;
            end
        end

        // Every word landing in the buffer is the next one written.
        if (u.land) begin
            if (landed >= wr_log.size())       fail("word landed that was never written");
            else if (fifo_q !== wr_log[landed])
                fail($sformatf("landed %03h, expected word #%0d = %03h", fifo_q, landed, wr_log[landed]));
            landed++;
        end

        if (u.count > DEPTH || u.used > DEPTH) fail($sformatf("count %0d / used %0d > DEPTH", u.count, u.used));
        if (u.count > u.used)                  fail("count > used");

        // FWFT contract.
        if (!empty) begin
            if (sb.size() == 0)            fail("empty deasserted with nothing written");
            else if (dout !== sb[0])       fail($sformatf("dout = %03h, expected oldest word %03h", dout, sb[0]));
        end

        if (rd_en) begin
            rd_cycles++;
            if (empty) begin
                // 64 words written is far past the IP's pointer-sync latency.
                if (sb.size() > 64 || (strict && sb.size() > 0)) begin
                    rd_bubbles++;
                    fail("rd_en saw empty while the IP held data (bubble)");
                end
            end else if (sb.size() != 0) begin
                void'(sb.pop_front());
                pops++;
            end
        end

        rd_en <= ($urandom % 100) < rd_pct;
    end
end

// ---------------------------------------------------------------- sequencing
task automatic phase(input string name, input int wp, input int rp, input int cycles);
    $display("[%0t] %s: wr %0d%%, rd %0d%%", $time, name, wp, rp);
    wr_pct = wp;
    rd_pct = rp;
    repeat (cycles) @(posedge RdClk);
endtask

// Stop writes, let the write pointer reach the read side, then read flat out:
// from here on every rd_en must pop until the FIFO is empty.
task automatic strict_drain(input string name, input int cycles);
    phase({name, " (settle)"}, 0, 0, 64);
    strict = 1;
    phase(name, 0, 100, cycles);
    strict = 0;
endtask

initial begin
    int seed, s, dummy, fw_lat;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_fifo_reg_to_fwft.vcd");
        $dumpvars(0, tb_fifo_reg_to_fwft);
    end

    repeat (20) @(posedge RdClk);
    @(negedge RdClk) arst = 0;
    repeat (20) @(posedge RdClk);

    phase("fill until full", 100, 0, 10_000);
    if (!Full) fail("IP not Full after 10000 writes with no reads");
    $display("    held when full: %0d words (IP + %0d in the wrapper)", sb.size(), u.count);
    if (u.count != DEPTH) fail($sformatf("wrapper prefetched %0d words, expected %0d", u.count, DEPTH));

    strict_drain("drain from full, writes off", 2_000);
    phase("streaming",            100, 100, 20_000);
    phase("random both sides",     50,  50, 20_000);
    phase("writes faster",         80,  30, 20_000);
    phase("reads faster",          30,  80, 20_000);
    phase("bursty reads",         100,  95, 20_000);
    strict_drain("final drain, writes off", 6_000);

    if (!empty || !fifo_empty || sb.size() != 0 || u.used != 0)
        fail("not empty after draining with writes off");

    // First-word latency: one write into an empty FIFO, WrClk edge -> !empty.
    @(negedge WrClk) wr_pct = 100;
    @(negedge WrClk) wr_pct = 0;   // WrEn now high for exactly one cycle
    @(posedge WrClk);              // this edge writes the word
    fw_lat = 0;
    while (empty && fw_lat < 50) begin @(posedge RdClk); fw_lat++; end
    $display("first word: !empty %0d RdClk edges after the write (IP Empty -> +%0d)", fw_lat, LAT + 1);
    if (empty) fail("single word never came out");
    rd_pct = 100;
    repeat (10) @(posedge RdClk);

    $display("%0d writes, %0d pops, max %0d words held", writes, pops, max_held);
    $display("IP RdEn->Q latency measured: %0d (LAT=%0d)", meas_lat, LAT);
    $display("rd_en cycles: %0d, bubbles with data in the IP: %0d", rd_cycles, rd_bubbles);

    if (meas_lat < 0) fail("IP latency never measured");
    if (pops != writes) fail($sformatf("%0d writes but %0d pops", writes, pops));

    if (errors == 0) $display("PASS tb_fifo_reg_to_fwft (seed %0d)", seed);
    else             $display("FAIL tb_fifo_reg_to_fwft: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
