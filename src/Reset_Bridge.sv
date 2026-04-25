module Reset_Bridge (
    input   logic external_rstn,

    input   logic clock,
    output  logic internal_rstn
);

logic q1;
logic q2;

always_ff @(posedge clock or negedge external_rstn) begin
    if (!external_rstn) begin
        q1 <= 1'b0;
        q2 <= 1'b0;
    end else begin
        q1 <= 1'b1;
        q2 <= q1;
    end
end


assign internal_rstn = q2;


endmodule