// Fixed Priority AXI Stream Packet Arbiter. Highest index wins. Only re-evaluates between packets, 
// so a packet will always be sent in its entirety before switching to another source.
module axis_packet_arbiter #(
    parameter int N = 2
) (
    input   logic clk,
    input   logic rst,

    input   logic [N-1:0][7:0]  s_axis_tdata,
    input   logic [N-1:0]       s_axis_tvalid,
    input   logic [N-1:0]       s_axis_tlast,
    output  logic [N-1:0]       s_axis_tready,

    output  logic [7:0]         m_axis_tdata,
    output  logic               m_axis_tvalid,
    output  logic               m_axis_tlast,
    input   logic               m_axis_tready
);

logic locked;
logic [$clog2(N)-1:0] source, next_source;

always_comb begin
    next_source = source;
    for (int i = 0; i < N; i++) begin
        if (s_axis_tvalid[i]) next_source = i[$clog2(N)-1:0];
    end
end

always_ff @(posedge clk) begin
    if (rst) begin
        locked <= 0;
        source <= 0;
    end else begin
        if (!locked) begin
            if (|s_axis_tvalid) begin
                source <= next_source;
                locked <= 1;
            end
        end else if (m_axis_tvalid && m_axis_tready && m_axis_tlast) begin
            locked <= 0;
        end
    end
end

always_comb begin
    m_axis_tdata = s_axis_tdata[source];
    m_axis_tlast = s_axis_tlast[source];
    m_axis_tvalid = s_axis_tvalid[source] && locked;
    s_axis_tready = '0;
    s_axis_tready[source] = m_axis_tready && locked;
end

endmodule
