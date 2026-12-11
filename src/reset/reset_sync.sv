module reset_sync (
    input  logic arst,      // async to clk
    input  logic clk,
    output logic rst        // fully synchronous, active high
);
    // (* ASYNC_REG = "TRUE" *) logic [1:0] s = '1;  // start in reset
    logic [1:0] s = '1;  // start in reset

    always_ff @(posedge clk)
        s <= {s[0], arst};

    assign rst = s[1];
endmodule
