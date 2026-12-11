// Behavioral stand-in for the Gowin rx_arp_event_fifo IP (simulation only).
//
// Same ports as src/ip/gowin_fifo/rx_arp_event_fifo/rx_arp_event_fifo.v: dual
// clock, 8 x 80, first-word-fall-through, no output register. Pointers cross
// as Gray code through two flops, so Empty lags a write by a couple of RdClk
// cycles, like the real thing. Writes while Full are dropped.
//
// Used because Icarus (which can run the netlist) gets the widths of nested
// packed-struct members wrong in rx_manager, and Verilator (which gets them
// right) can't run Gowin's prim_sim.v.
`timescale 1ns/1ps

module rx_arp_event_fifo (
    input  wire [79:0] Data,
    input  wire        Reset,
    input  wire        WrClk,
    input  wire        RdClk,
    input  wire        WrEn,
    input  wire        RdEn,
    output wire [79:0] Q,
    output wire        Empty,
    output wire        Full
);

localparam int AW    = 3;
localparam int DEPTH = 1 << AW;

logic [79:0] mem [0:DEPTH-1];

logic [AW:0] wptr, rptr, wgray, rgray;
logic [AW:0] wgray_s1, wgray_s2, rgray_s1, rgray_s2;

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
assign Q     = mem[rptr[AW-1:0]];

always_ff @(posedge WrClk or posedge Reset) begin
    if (Reset) begin
        wptr  <= '0;
        wgray <= '0;
    end else if (WrEn && !Full) begin
        mem[wptr[AW-1:0]] <= Data;
        wptr  <= wptr + 1'b1;
        wgray <= (wptr + 1'b1) ^ ((wptr + 1'b1) >> 1);
    end
end

always_ff @(posedge RdClk or posedge Reset) begin
    if (Reset) begin
        rptr  <= '0;
        rgray <= '0;
    end else if (RdEn && !Empty) begin
        rptr  <= rptr + 1'b1;
        rgray <= (rptr + 1'b1) ^ ((rptr + 1'b1) >> 1);
    end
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
