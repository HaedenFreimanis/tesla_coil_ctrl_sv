module Clock_Domain_Crossing_2FF(
    input   clk_sync,
    input   rstn_sync,
    
    input   signal_async,
    output  signal_sync
);


reg sync_reg0;
reg sync_reg1;

always @(posedge clk_sync or negedge rstn_sync) begin
    if (!rstn_sync) begin
        sync_reg0 <= 0;
        sync_reg1 <= 0;
    end
    else begin
        sync_reg0 <= signal_async;
        sync_reg1 <= sync_reg0;
    end
end

assign signal_sync = sync_reg1;

endmodule