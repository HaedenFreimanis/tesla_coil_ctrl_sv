// Behavioral stand-in for the Gowin packet_buffer_fifo IP (simulation only).
//
// Same ports as src/ip/gowin_fifo/packet_buffer_fifo/fifo_top/packet_buffer_fifo.v:
// dual clock, 4096 x 9, Standard FIFO with Output Registers, not controlled by
// RdEn. A word read with RdEn at edge t is in the RAM output latch after t and
// on Q after t+1 (RdEn -> Q latency 2), and Q cannot be stalled: that is what
// fifo_reg_to_fwft (LAT = 2) expects. Pointers cross as Gray code through two
// flops. Checked against the same contract test as the netlist
// (./run.sh fwft runs tb_fifo_reg_to_fwft on both).
`timescale 1ns/1ps

module packet_buffer_fifo (
    input  wire [8:0]  Data,
    input  wire        Reset,
    input  wire        WrClk,
    input  wire        RdClk,
    input  wire        WrEn,
    input  wire        RdEn,
    output wire [12:0] Wnum,
    output wire [12:0] Rnum,
    output wire [8:0]  Q,
    output wire        Empty,
    output wire        Full
);

localparam int AW    = 12;
localparam int DEPTH = 1 << AW;

logic [8:0] mem [0:DEPTH-1];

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
assign Wnum  = 13'(wptr - rptr_wr);
assign Rnum  = 13'(wptr_rd - rptr);

logic [8:0] ram_q, q_reg;
assign Q = q_reg;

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
        ram_q <= '0;
        q_reg <= '0;
    end else begin
        if (RdEn && !Empty) begin
            ram_q <= mem[rptr[AW-1:0]];
            rptr  <= rptr + 1'b1;
            rgray <= (rptr + 1'b1) ^ ((rptr + 1'b1) >> 1);
        end
        q_reg <= ram_q;     // output register, free running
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
