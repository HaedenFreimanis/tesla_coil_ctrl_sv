// Self-checking testbench for tx_manager: AXI-Stream frames in on clk (50 MHz,
// like ethernet_io), out to a model of the Gowin TSMAC TX interface on
// tx_mac_clk (125 MHz). Uses the real packet_buffer_fifo netlist (Icarus) or
// sim/models/packet_buffer_fifo_model.sv.
//
// Frames have random lengths (60-byte ARP-sized, 1280-byte ADC-sized, and
// anything in 60..1514) and a byte pattern derived from (frame, byte), so a
// dropped, repeated or extra byte shows up at once. Checks:
//   - every frame comes out of the MAC whole, in order, tx_mac_last on its last
//     byte and nowhere else
//   - the MAC TX protocol (tsmac_tx_model): valid held for the whole frame, no X
//   - s_axis_tready is not X and the source is never starved for good
//   - at 100 Mbps the FIFO fills and s_axis_tready backpressure is exercised
//   - more than 256 frames, so the 8-bit packet counters wrap
//
// Plusargs: +seed=<n>  +vcd
`timescale 1ns/1ps

module tb_tx_manager;

// ------------------------------------------------------------------ clocks/reset
logic clk = 0, tx_mac_clk = 0, arst = 1;
always #10.000 clk = ~clk;             // 50 MHz, like ethernet_io's clk
initial begin
    #1.7;
    forever #4.0007 tx_mac_clk = ~tx_mac_clk;   // ~125 MHz, drifts against clk
end

// ------------------------------------------------------------------ DUT
logic [7:0] s_axis_tdata;
logic       s_axis_tvalid, s_axis_tlast;
wire        s_axis_tready;

wire  [7:0] tx_mac_data;
wire        tx_mac_ready, tx_mac_valid, tx_mac_last;

tx_manager dut (
    .clk(clk), .rst(arst),
    .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(s_axis_tvalid),
    .s_axis_tlast(s_axis_tlast), .s_axis_tready(s_axis_tready),
    .tx_mac_data(tx_mac_data), .tx_mac_clk(tx_mac_clk), .tx_mac_ready(tx_mac_ready),
    .tx_mac_valid(tx_mac_valid), .tx_mac_last(tx_mac_last)
);

tsmac_tx_model mac (
    .tx_mac_clk(tx_mac_clk), .arst(arst),
    .tx_mac_data(tx_mac_data), .tx_mac_valid(tx_mac_valid),
    .tx_mac_last(tx_mac_last), .tx_mac_ready(tx_mac_ready)
);

// ------------------------------------------------------------------ frames
localparam int MAXF = 1000;
int len_of [MAXF];
int nframes = 0;          // frames the source may send so far

function automatic logic [7:0] pattern(input int f, input int k);
    return 8'(f * 97 + k * 5 + (k >> 8) + 1);
endfunction

int errors = 0;
task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
endtask

// ------------------------------------------------------------------ source (clk)
int src_pct = 100;
int tx_f = 0, tx_b = 0;   // frame/byte currently on (or next onto) s_axis
int src_stall = 0, max_src_stall = 0, tready_low = 0;

always @(posedge clk) begin
    if (arst) begin
        s_axis_tvalid <= 0;
        s_axis_tlast  <= 0;
        s_axis_tdata  <= 0;
    end else begin
        if (s_axis_tready === 1'bx) fail("X on s_axis_tready");
        if (s_axis_tvalid && !s_axis_tready) begin
            src_stall++;
            tready_low++;
            if (src_stall > max_src_stall) max_src_stall = src_stall;
        end else src_stall = 0;

        if (s_axis_tvalid && s_axis_tready) begin
            if (s_axis_tlast) begin tx_f++; tx_b = 0; end
            else              tx_b++;
        end
        if (!s_axis_tvalid || s_axis_tready) begin
            if (tx_f < nframes && ($urandom % 100) < src_pct) begin
                s_axis_tvalid <= 1;
                s_axis_tdata  <= pattern(tx_f, tx_b);
                s_axis_tlast  <= (tx_b == len_of[tx_f] - 1);
            end else begin
                s_axis_tvalid <= 0;
                s_axis_tlast  <= 0;
            end
        end
    end
end

// ------------------------------------------------------------------ sink (tx_mac_clk)
int rx_f = 0, rx_b = 0;
int bad_frames = 0;
bit frame_bad = 0;

always @(posedge tx_mac_clk) begin
    if (!arst && tx_mac_valid === 1'b1 && tx_mac_ready) begin
        if (rx_f >= nframes) begin
            if (!frame_bad) fail($sformatf("byte %02h out of the MAC, but no frame %0d was sent", tx_mac_data, rx_f));
            frame_bad = 1;
        end else begin
            if (rx_b < len_of[rx_f] && tx_mac_data !== pattern(rx_f, rx_b)) begin
                if (!frame_bad)
                    fail($sformatf("frame %0d (len %0d) byte %0d: got %02h, expected %02h",
                                   rx_f, len_of[rx_f], rx_b, tx_mac_data, pattern(rx_f, rx_b)));
                frame_bad = 1;
            end
            if (rx_b == len_of[rx_f] - 1 && !tx_mac_last) begin
                if (!frame_bad)
                    fail($sformatf("frame %0d: no tx_mac_last on its last byte (%0d)", rx_f, rx_b));
                frame_bad = 1;
            end
        end
        rx_b++;
        if (tx_mac_last) begin
            if (rx_f < nframes && rx_b != len_of[rx_f]) begin
                if (!frame_bad)
                    fail($sformatf("frame %0d: MAC got %0d bytes, expected %0d", rx_f, rx_b, len_of[rx_f]));
                frame_bad = 1;
            end
            if (frame_bad) bad_frames++;
            frame_bad = 0;
            rx_f++;
            rx_b = 0;
        end
    end
end

// ------------------------------------------------------------------ sequencing
function automatic int rand_len(input int kind);
    case (kind)
        0:       return 60;
        1:       return 1280;
        default: return 60 + ($urandom % (1514 - 60 + 1));
    endcase
endfunction

// Queue n more frames (kind -1 = mixed) and wait for the MAC to send them.
bit aborted = 0;
task automatic run(input string name, input int n, input int kind, input int spct, input int rperiod);
    int target, idle, prev_frames;
    if (!aborted) begin
        $display("[%0t] %s: %0d frames, source %0d%%, MAC ready every %0d cycle(s)", $time, name, n, spct, rperiod);
        src_pct = spct;
        mac.ready_period = rperiod;
        for (int i = 0; i < n; i++)
            len_of[nframes + i] = rand_len(kind < 0 ? $urandom % 3 : kind);
        nframes += n;
        target = nframes;
        idle   = 0;
        while (mac.frames < target && !aborted) begin
            prev_frames = mac.frames;
            @(posedge tx_mac_clk);
            idle = (mac.frames == prev_frames && !(tx_mac_valid && tx_mac_ready)) ? idle + 1 : 0;
            if (idle > 200_000) begin
                fail($sformatf("timeout: nothing out of the MAC for 200k cycles (%0d/%0d frames out, source at frame %0d byte %0d, tready=%b)",
                               mac.frames, target, tx_f, tx_b, s_axis_tready));
                aborted = 1;
            end
        end
    end
endtask

initial begin
    int seed, s, dummy;
    if ($value$plusargs("seed=%d", seed)) begin s = seed; dummy = $urandom(s); end
    else seed = 0;
    if ($test$plusargs("vcd")) begin
        $dumpfile("tb_tx_manager.vcd");
        $dumpvars(0, tb_tx_manager);
    end

    repeat (10) @(posedge clk);
    @(negedge clk) arst = 0;
    repeat (20) @(posedge clk);

    run("mixed, 1000M",                  40, -1, 100,  1);
    run("mixed, bursty source",          40, -1,  30,  1);
    run("1280B, 100M (FIFO fills)",      15,  1, 100, 10);
    run("mixed, 100M, bursty source",    15, -1,  60, 10);
    run("60B back to back (wraps cnt)", 260,  0, 100,  1);
    run("mixed, 1000M",                  30, -1, 100,  1);

    repeat (200) @(posedge tx_mac_clk);
    if (rx_b != 0 && !aborted) fail("simulation ended mid-frame");
    if (rx_f != nframes)       fail($sformatf("%0d frames sent, %0d out of the MAC", nframes, rx_f));
    if (tready_low == 0)       fail("s_axis_tready never pushed back; the 100M phase is not exercising Full");
    errors += mac.errors;

    $display("%0d frames, %0d bad, %0d source cycles held off by tready (longest %0d)",
             rx_f, bad_frames, tready_low, max_src_stall);
    if (errors == 0) $display("PASS tb_tx_manager (seed %0d)", seed);
    else             $display("FAIL tb_tx_manager: %0d errors (seed %0d)", errors, seed);
    $finish;
end

endmodule
