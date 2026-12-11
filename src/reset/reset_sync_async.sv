// Reset synchronizer: asserts asynchronously, deasserts synchronously.
//
// Use instead of reset_sync for a clock that may stop while reset is asserted
// (e.g. rx_mac_clk, from the PHY's RXC, which stops while the PHY is held in
// reset). rst goes high as soon as arst does, with or without clock edges, and
// stays high until two clk edges after arst is released, so the logic is reset
// once the clock comes back.
module reset_sync_async (
    input  logic arst,      // async to clk
    input  logic clk,
    output logic rst        // asserts async, deasserts on clk, active high
);
    logic [1:0] s = '1;     // start in reset

    always_ff @(posedge clk or posedge arst) begin
        if (arst)   s <= '1;
        else        s <= {s[0], 1'b0};
    end

    assign rst = s[1];
endmodule
