// Contract test for the adc_fifo IP: runs against the real Gowin post-PnR
// netlist (adc_fifo.vo + prim_sim.v, Icarus only) or the behavioral model in
// sim/models, to show the model behaves the way tx_adc_data relies on.
//
// Checks, using a scoreboard of accepted writes:
//   - first-word-fall-through: whenever !Empty, Q is the oldest unread word
//   - every word comes out once, in order; reads while Empty are ignored
//   - Rnum never overstates how many words are really in the FIFO
//     (tx_adc_data reads DATA_BYTES words once Rnum > DATA_BYTES without
//     looking at Empty, so this is the property that matters)
//   - the FIFO never holds more than 4096 words; Full blocks writes
//   - Empty is never low without data; Empty/Rnum return to 0 when drained,
//     Rnum reaches 4096 when full
// Reports how far Rnum lags the true occupancy (clock-crossing latency).
//
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_adc_fifo;

localparam int DEPTH = 4096;

logic WrClk = 0, RdClk = 0, Reset = 1;
always #4.000 RdClk = ~RdClk;          // 125 MHz, like clk in tx_adc_data
initial begin
    #1.3;
    forever #20.002 WrClk = ~WrClk;    // ~25 MHz, like adc_clk
end

logic [7:0]  Data;
logic        WrEn, RdEn;
wire  [12:0] Rnum;
wire  [7:0]  Q;
wire         Empty, Full;

adc_fifo dut (
    .Data(Data), .Reset(Reset), .WrClk(WrClk), .RdClk(RdClk),
    .WrEn(WrEn), .RdEn(RdEn), .Rnum(Rnum), .Q(Q), .Empty(Empty), .Full(Full)
);

int errors = 0;
int wr_pct = 100;   // chance WrEn is high on a WrClk cycle
int rd_pct = 0;     // chance RdEn is high on a RdClk cycle

logic [7:0] sb [$];  // scoreboard: words accepted but not yet read
int writes = 0, reads = 0, max_lag = 0, max_rnum = 0, min_occ_full = DEPTH;
int lag_sum = 0, lag_n = 0;

task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t: %s (occupancy %0d, Rnum %0d)", $time, msg, sb.size(), Rnum);
endtask

// ---------------------------------------------------------------- write side
always @(posedge WrClk) begin
    if (Reset) begin
        WrEn <= 0;
        Data <= 0;
    end else begin
        if (WrEn && !Full) begin
            sb.push_back(Data);
            writes++;
            if (sb.size() > DEPTH) fail("more than DEPTH words accepted");
        end
        if (Full && sb.size() < min_occ_full) min_occ_full = sb.size();
        WrEn <= ($urandom % 100) < wr_pct;
        Data <= Data + 8'd1;
    end
end

// ---------------------------------------------------------------- read side
// The Gowin netlist's Rnum is registered: for one RdClk cycle after a read it
// still counts the word just read (Empty updates immediately). That is
// tolerated and counted in stale_after_read; anything beyond it is an error.
int   stale_after_read = 0;
logic rd_prev = 0;   // a word was read on the previous RdClk edge

always @(posedge RdClk) begin : rd
    int lag;
    logic rd_now;
    logic [7:0] popped;
    if (Reset) begin
        RdEn <= 0;
        rd_prev = 0;
    end else begin
        rd_now = 0;
        if ((^{Empty, Rnum}) === 1'bx)
            fail("X on Empty/Rnum");

        if (Rnum > sb.size() + rd_prev)
            fail("Rnum overstates occupancy");
        else if (Rnum > sb.size())
            stale_after_read++;
        lag = sb.size() - Rnum;
        if (lag > max_lag) max_lag = lag;
        if (lag > 0) lag_sum += lag;
        lag_n++;
        if (Rnum > max_rnum) max_rnum = Rnum;
        if (Empty && Rnum > rd_prev)
            fail("Empty with Rnum > 0");

        if (!Empty) begin
            if (sb.size() == 0) begin
                fail("Empty deasserted with nothing written");
            end else if (Q !== sb[0]) begin
                fail($sformatf("Q = %02h, expected oldest word %02h", Q, sb[0]));
            end
            if (RdEn && sb.size() != 0) begin
                popped = sb.pop_front();
                reads++;
                rd_now = 1;
            end
        end
        rd_prev = rd_now;
        RdEn <= ($urandom % 100) < rd_pct;
    end
end

// ---------------------------------------------------------------- sequencing
task automatic phase(input string name, input int wp, input int rp, input int rd_cycles);
    $display("[%0t] %s: wr %0d%%, rd %0d%%", $time, name, wp, rp);
    wr_pct = wp;
    rd_pct = rp;
    repeat (rd_cycles) @(posedge RdClk);
endtask

initial begin
    int seed, s, dummy;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_adc_fifo.vcd");
        $dumpvars(0, tb_adc_fifo);
    end

    repeat (20) @(posedge RdClk);
    @(negedge RdClk) Reset = 0;

    phase("fill until full",          100,   0, 24_000);
    if (!Full)          fail("not Full after 4096+ writes with no reads");
    if (max_rnum != DEPTH) fail($sformatf("Rnum peaked at %0d, expected %0d", max_rnum, DEPTH));
    phase("drain (writes still on)",  100, 100,  8_000);
    phase("tx_adc_data-like reads",   100,  30, 40_000);
    phase("slow reads, overflowing",  100,   5, 40_000);
    phase("random both sides",         50,  20, 40_000);
    phase("drain, writes off",          0, 100,  8_000);
    if (!Empty || Rnum != 0 || sb.size() != 0)
        fail("not empty after draining with writes off");

    $display("%0d writes, %0d reads, Rnum max %0d", writes, reads, max_rnum);
    $display("Rnum lag behind true occupancy: max %0d, mean %0.2f words", max_lag, $itor(lag_sum) / lag_n);
    $display("lowest true occupancy while Full: %0d", min_occ_full);
    $display("cycles where Rnum still counted the word read on the previous edge: %0d", stale_after_read);

    if (errors == 0) $display("PASS tb_adc_fifo (seed %0d)", seed);
    else             $display("FAIL tb_adc_fifo: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
