// Behavioral stand-in for the Gowin adc_fifo IP (simulation only).
//
// Same ports as src/ip/gowin_fifo/adc_fifo/adc_fifo.v: dual clock, 4096 x 8,
// first-word-fall-through, no output register, Rnum in the read clock domain.
// Pointers cross domains as Gray code through two flops, like a real async FIFO,
// so Rnum lags writes by a couple of RdClk cycles. Like the Gowin netlist, Rnum
// is registered: for one RdClk cycle after a read it still counts the word just
// read, while Empty updates immediately (checked by tb_adc_fifo).
//
// Use this for fast runs; sim/run.sh "netlist" builds against the real
// post-PnR netlist (adc_fifo.vo + Gowin prim_sim.v) instead.
`timescale 1ns/1ps

module adc_fifo (
    input  wire [7:0]  Data,
    input  wire        Reset,
    input  wire        WrClk,
    input  wire        RdClk,
    input  wire        WrEn,
    input  wire        RdEn,
    output wire [12:0] Rnum,
    output wire [7:0]  Q,
    output wire        Empty,
    output wire        Full
);

localparam int AW    = 12;
localparam int DEPTH = 1 << AW;

logic [7:0] mem [0:DEPTH-1];

logic [AW:0] wptr, rptr;          // binary, one extra wrap bit
logic [AW:0] wgray, rgray;
logic [AW:0] wgray_s1, wgray_s2;  // write pointer synced into RdClk
logic [AW:0] rgray_s1, rgray_s2;  // read pointer synced into WrClk

function automatic logic [AW:0] bin2gray(input logic [AW:0] b);
    return b ^ (b >> 1);
endfunction

function automatic logic [AW:0] gray2bin(input logic [AW:0] g);
    logic [AW:0] b;
    b[AW] = g[AW];
    for (int i = AW-1; i >= 0; i--) b[i] = b[i+1] ^ g[i];
    return b;
endfunction

wire [AW:0] wptr_rd = gray2bin(wgray_s2);
wire [AW:0] rptr_wr = gray2bin(rgray_s2);

assign Full  = (wptr - rptr_wr) == DEPTH[AW:0];
assign Empty = (wptr_rd == rptr);
logic [12:0] rnum_q;
assign Rnum  = rnum_q;
assign Q     = mem[rptr[AW-1:0]];

always_ff @(posedge WrClk or posedge Reset) begin
    if (Reset) begin
        wptr  <= '0;
        wgray <= '0;
    end else if (WrEn && !Full) begin
        mem[wptr[AW-1:0]] <= Data;
        wptr  <= wptr + 1'b1;
        wgray <= bin2gray(wptr + 1'b1);
    end
end

always_ff @(posedge RdClk or posedge Reset) begin
    if (Reset) begin
        rptr  <= '0;
        rgray <= '0;
    end else if (RdEn && !Empty) begin
        rptr  <= rptr + 1'b1;
        rgray <= bin2gray(rptr + 1'b1);
    end
end

always_ff @(posedge RdClk or posedge Reset) begin
    if (Reset) rnum_q <= '0;
    else       rnum_q <= wptr_rd - rptr;
end

always_ff @(posedge RdClk or posedge Reset) begin
    if (Reset) {wgray_s2, wgray_s1} <= '0;
    else       {wgray_s2, wgray_s1} <= {wgray_s1, wgray};
end

always_ff @(posedge WrClk or posedge Reset) begin
    if (Reset) {rgray_s2, rgray_s1} <= '0;
    else       {rgray_s2, rgray_s1} <= {rgray_s1, rgray};
end

endmodule
