// Makes a Gowin FIFO IP configured as
//     Standard FIFO, Output Registers Selected, "Controlled by RdEn" OFF
// look like a first-word-fall-through FIFO with no output register latency.
//
// In that configuration Q is a free-running pipeline: a word appears on Q
// exactly LAT RdClk cycles after the edge that samples RdEn (LAT = 2: BSRAM
// read + output register), and it cannot be stalled. So this module:
//   1. reads ahead from the IP whenever the landing buffer has room for every
//      word already in flight (credit counter `used`),
//   2. tracks which cycles carry a real word on Q with a LAT-deep valid pipe,
//   3. catches those words in a DEPTH-entry register FIFO whose head is dout.
//
// DEPTH = LAT + 2 sustains one word per cycle without any combinational path
// from rd_en to the IP's RdEn. (LAT + 1 would also work, but only with rd_en
// feeding fifo_rden combinationally.)
//
// Costs: a word written into an empty FIFO shows up LAT + 1 cycles later than
// with the IP's own FWFT mode, and the IP's Rnum doesn't count the up to DEPTH
// words held here (true occupancy is about Rnum + used).
//
// The IP masks RdEn while Empty; fifo_rden is gated with !fifo_empty anyway,
// so every RdEn issued here is a real read.
module fifo_reg_to_fwft #(
    parameter int W     = 9,
    parameter int LAT   = 2,         // RdEn -> Q latency of the IP, >= 2
    parameter int DEPTH = LAT + 2    // landing buffer entries, power of 2
)(
    input   logic           clk,         // the IP's RdClk
    input   logic           rst,

    // To the Gowin FIFO IP read port
    output  logic           fifo_rden,
    input   logic           fifo_empty,
    input   logic [W-1:0]   fifo_q,

    // First-word-fall-through read port
    output  logic [W-1:0]   dout,        // valid whenever !empty
    output  logic           empty,
    input   logic           rd_en        // pop dout; ignored while empty
);

localparam int CW = $clog2(DEPTH + 1);
localparam int PW = $clog2(DEPTH);

initial begin
    if (LAT < 2)              $fatal(1, "fifo_reg_to_fwft: LAT must be >= 2");
    if (DEPTH != (1 << PW))   $fatal(1, "fifo_reg_to_fwft: DEPTH must be a power of 2");
    if (DEPTH < LAT + 1)      $fatal(1, "fifo_reg_to_fwft: DEPTH must be >= LAT + 1");
end

wire pop = rd_en && !empty;

// 1) Credits: words in the landing buffer + words in flight through the IP.
logic [CW-1:0] used;

assign fifo_rden = !fifo_empty && (used < CW'(DEPTH));

always_ff @(posedge clk) begin
    if (rst)   used <= '0;
    else        used <= used + CW'(fifo_rden) - CW'(pop);
end

// 2) Which cycles have a real word on fifo_q.
logic [LAT-1:0] vpipe;

always_ff @(posedge clk) begin
    if (rst)    vpipe <= '0;
    else        vpipe <= {vpipe[LAT-2:0], fifo_rden};
end

wire land = vpipe[LAT-1];

// 3) Landing buffer with fall-through output.
logic [W-1:0]  mem [DEPTH];
logic [PW-1:0] wp, rp;
logic [CW-1:0] count;

always_ff @(posedge clk) begin
    if (land) mem[wp] <= fifo_q;
end

always_ff @(posedge clk) begin
    if (rst) begin
        wp    <= '0;
        rp    <= '0;
        count <= '0;
    end else begin
        wp    <= wp + PW'(land);
        rp    <= rp + PW'(pop);
        count <= count + CW'(land) - CW'(pop);
    end
end

assign dout  = mem[rp];
assign empty = (count == '0);

endmodule
