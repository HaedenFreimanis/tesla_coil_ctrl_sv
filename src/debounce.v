module debounce(
    input clkin,
    input rstn,
    input button_in,
    output reg button_out
);

reg in_reg0;
reg in_reg1;
reg in_reg2;

localparam stable_clock_cycles = 32'd2500000; //50ms at 50MHz


always @(posedge clkin or negedge rstn) begin
    if (!rstn) begin
        in_reg0 <= 0;
        in_reg1 <= 0;
        in_reg2 <= 0;
    end 
    else begin
        in_reg0 <= button_in;
        in_reg1 <= in_reg0;
        in_reg2 <= in_reg1;
    end
end


reg [31:0] counter;

always @(posedge clkin or negedge rstn) begin
    if (!rstn) begin
        counter <= 0;
    end
    else begin
        if (in_reg1 == in_reg2) begin
            counter <= counter + 1;
        end
        else begin
            counter <= 0;
        end
    end
end


always @(posedge clkin or negedge rstn) begin
    if (!rstn) begin
        button_out <= 0;
    end
    else begin
        if (counter >= stable_clock_cycles) begin
            button_out <= in_reg2;
        end
    end

end

 





endmodule