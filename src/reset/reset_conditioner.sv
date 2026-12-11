module reset_conditioner #(
    parameter int HOLD_BITS = 20          // 2^20 cycles ≈ 20 ms @ 50 MHz
)(
    input  logic clk_ref,                 // free-running board oscillator
    input  logic btn_n,                   // raw, bouncy
    input  logic pll_locked,              // async to clk_ref
    output logic rst                      // registered, active high
);
    // (* ASYNC_REG = "TRUE" *) logic [1:0] btn_s  = '0;
    // (* ASYNC_REG = "TRUE" *) logic [1:0] lock_s = '0;
    logic [1:0] btn_s  = '0;
    logic [1:0] lock_s = '0;

    logic [HOLD_BITS-1:0] cnt = '0;
    logic rst_r = 1'b1;

    always_ff @(posedge clk_ref) begin
        btn_s  <= {btn_s[0],  btn_n};
        lock_s <= {lock_s[0], pll_locked};

        if (!btn_s[1] || !lock_s[1]) begin
            cnt   <= '0;                  // any bounce restarts the hold
            rst_r <= 1'b1;
        end else if (!(&cnt)) begin
            cnt   <= cnt + 1'b1;
        end else begin
            rst_r <= 1'b0;
        end
    end

    assign rst = rst_r;
endmodule
