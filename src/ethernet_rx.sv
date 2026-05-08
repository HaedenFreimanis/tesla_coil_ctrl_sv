module ethernet_rx
    import ethernet_frame_types_pkg::*;
    import ethernet_parameters_pkg::*;
(
    input logic rstn, clk,
    
    input logic rx_mac_clk,
    input logic [7:0] rx_mac_data,
    input logic rx_mac_valid, rx_mac_last, rx_mac_error,

    arp_if.producer arp
);

logic rstn_rx_mac_clk;
Reset_Bridge u_Reset_Bridge (
    .external_rstn(rstn),
    .clock(rx_mac_clk),
    .internal_rstn(rstn_rx_mac_clk)
);

assign arp.clk   = rx_mac_clk;
assign arp.rstn  = rstn_rx_mac_clk;



typedef enum {
    WAIT_FRAME,
    READ_FRAME,
    LAST_FRAME,
    VALID_FRAME,
    ERROR_FRAME,
    XXX
} state_e;

state_e state, next;

always_ff @(posedge rx_mac_clk or negedge rstn_rx_mac_clk) begin
    if (!rstn_rx_mac_clk)   state <= WAIT_FRAME;
    else                    state <= next;
end

always_comb begin
    next = XXX;
    case (state)
        WAIT_FRAME: begin
            if      (rx_mac_valid && rx_mac_last)   next = ERROR_FRAME;
            else if (rx_mac_valid)                  next = READ_FRAME;
            else                                    next = WAIT_FRAME;  //@ loopback
        end
        READ_FRAME: begin
            if      (rx_mac_last && rx_mac_error)   next = ERROR_FRAME;
            else if (rx_mac_last)                   next = LAST_FRAME;
            else                                    next = READ_FRAME;  //@ loopback
        end
        LAST_FRAME: begin
                                                    next = VALID_FRAME;
        end
        VALID_FRAME: begin
                                                    next = WAIT_FRAME;
        end
        ERROR_FRAME: begin
            if      (!rx_mac_valid)                 next = WAIT_FRAME;
            else                                    next = ERROR_FRAME; //@ loopback
        end
        default: next = XXX;
    endcase 
end

//logic [15:0] byte_idx;

logic [479:0] header_reg; // Stores first 60 bytes of ethernet frame (mac does not ouput FCS)
logic [59:0] header_reg_fill_mask;
ethernet_frame_arp_t header_reg_arp;
assign header_reg_arp = ethernet_frame_arp_t'(header_reg);


always_ff @(posedge rx_mac_clk or negedge rstn_rx_mac_clk) begin
    if (!rstn_rx_mac_clk) begin
        //byte_idx                <= '0;
        header_reg              <= '0;
        header_reg_fill_mask    <= '0;

        arp.arp_reply_requested     <= '0;
        arp.sender_hardware_address <= '0;
        arp.sender_protocol_address <= '0;
    end else begin
        arp.arp_reply_requested     <= '0;
        arp.sender_hardware_address <= '0;
        arp.sender_protocol_address <= '0;
        case (next)
            WAIT_FRAME: begin
                //byte_idx                <= '0;
                header_reg              <= '0;
                header_reg_fill_mask    <= '0;
            end
            READ_FRAME, LAST_FRAME: begin
                if (rx_mac_valid) begin
                    //byte_idx <= byte_idx + 16'd1;
                    header_reg_fill_mask <= {header_reg_fill_mask[58:0], 1'b1};
                    if (!header_reg_fill_mask[59]) begin
                        header_reg <= {header_reg[471:0], rx_mac_data};
                    end
                end
            end
            VALID_FRAME: begin
                if (header_reg_arp.eth_hdr.dest_mac                     == 48'hFF_FF_FF_FF_FF_FF    &&
                    header_reg_arp.eth_hdr.ethertype                    == 16'h08_06                &&
                    header_reg_arp.arp_packet.hardware_type             == 16'h00_01                &&
                    header_reg_arp.arp_packet.protocol_type             == 16'h08_00                &&
                    header_reg_arp.arp_packet.hardware_length           == 8'd6                     &&
                    header_reg_arp.arp_packet.protocol_length           == 8'd4                     &&
                    header_reg_arp.arp_packet.operation                 == 16'd1                    &&
                    header_reg_arp.arp_packet.target_protocol_address   == IPV4_ADDRESS 
                    ) begin
                    arp.arp_reply_requested      <= '1;
                    arp.sender_hardware_address  <= header_reg_arp.arp_packet.sender_hardware_address;
                    arp.sender_protocol_address  <= header_reg_arp.arp_packet.sender_protocol_address;
                end
            end
            ERROR_FRAME: begin
            end
            default: begin
                // byte_idx                <= 'x;
                header_reg              <= 'x;
                header_reg_fill_mask    <= 'x;

                arp.arp_reply_requested     <= 'x;
                arp.sender_hardware_address <= 'x;
                arp.sender_protocol_address <= 'x;
            end
        endcase
    end
end










endmodule