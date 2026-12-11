module gray_counter #(
    parameter SIZE = 5
) (
    input logic clk, 
    input logic rst, 
    input logic full, 
    input logic inc,
    output logic [SIZE-1:0] gray
);

logic [SIZE-1:0] gnext, bnext, bin;

always_ff @(posedge clk) begin
    if (rst)    {bin, gray} <= '0;
    else        {bin, gray} <= {bnext, gnext};
end 

assign bnext = !full ? bin + inc : bin;
assign gnext = (bnext>>1) ^ bnext;

endmodule
