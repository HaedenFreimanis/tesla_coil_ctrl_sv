module gray_to_bin #(
    parameter SIZE = 4
) (
    input   logic [SIZE-1:0] gray,
    output  logic [SIZE-1:0] bin
);

always_comb begin
    for (int i=0; i<SIZE; i++) begin
        bin[i] = ^(gray>>i);
    end
end
    
endmodule