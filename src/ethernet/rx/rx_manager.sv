module rx_manager
    import ethernet_frame_types_pkg::*;
    import ethernet_parameters_pkg::*;
(
    input   logic clk,
    input   logic rst,

    output  logic [79:0] arp_event_data,    // {Sender Hardware Address 48 bit, Sender Protocol Address 32 bit}
    output  logic        arp_event_fifo_empty,
    input   logic        arp_event_fifo_rd_en,
    
    input   logic       rx_mac_clk,
    input   logic [7:0] rx_mac_data,
    input   logic       rx_mac_valid, rx_mac_last, rx_mac_error
);

logic rx_mac_arst; // Use arst as rx_mac_clk may not be driven during reset.
reset_sync_async u_reset_sync_async (
    .arst(rst),
    .clk (rx_mac_clk),
    .rst (rx_mac_arst)
);

typedef enum {
    WAIT_FRAME,
    READ_FRAME,
    LAST_FRAME,
    VALID_FRAME,
    ERROR_FRAME,
    XXX
} state_e;

state_e state, next;

always_ff @(posedge rx_mac_clk or posedge rx_mac_arst) begin
    if (rx_mac_arst)    state <= WAIT_FRAME;
    else                state <= next;
end

wire crc_pass = rx_mac_valid && rx_mac_last && !rx_mac_error;
wire crc_fail = rx_mac_valid && rx_mac_last && rx_mac_error;

always_comb begin
    next = XXX;
    case (state)
        WAIT_FRAME: begin
            if      (rx_mac_valid && rx_mac_last)   next = ERROR_FRAME;
            else if (rx_mac_valid)                  next = READ_FRAME;
            else                                    next = WAIT_FRAME;  //@ loopback
        end
        READ_FRAME: begin
            if      (crc_fail)                      next = ERROR_FRAME;
            else if (crc_pass)                      next = LAST_FRAME;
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

logic [511:0]   header_reg; // Stores first 64 bytes of ethernet frame (mac does not ouput FCS).
logic [7:0]     byte_count;

ethernet_frame_arp_t header_reg_arp;
assign header_reg_arp = ethernet_frame_arp_t'(header_reg[511-:480]);

logic write_arp_event;

always_ff @(posedge rx_mac_clk or posedge rx_mac_arst) begin
    if (rx_mac_arst) begin
        header_reg      <= '0;
        byte_count      <= '0;
        write_arp_event <= '0;
    end else begin
        write_arp_event <= '0;
        case (next)
            WAIT_FRAME: begin
                header_reg  <= '0;
                byte_count  <= '0;
            end
            READ_FRAME, LAST_FRAME: begin
                if (rx_mac_valid) begin
                    if (byte_count < 64) begin
                        byte_count <= byte_count + 8'd1;    // Stops at 64.
                        header_reg[(511-8*byte_count)-:8] <= rx_mac_data;
                    end
                end
            end
            VALID_FRAME: begin
                if ((header_reg_arp.eth_hdr.dest_mac                    == 48'hFF_FF_FF_FF_FF_FF    ||
                    header_reg_arp.eth_hdr.dest_mac                     == SOURCE_MAC)              &&
                    header_reg_arp.eth_hdr.ethertype                    == 16'h08_06                &&
                    header_reg_arp.arp_packet.hardware_type             == 16'h00_01                &&
                    header_reg_arp.arp_packet.protocol_type             == 16'h08_00                &&
                    header_reg_arp.arp_packet.hardware_length           == 8'd6                     &&
                    header_reg_arp.arp_packet.protocol_length           == 8'd4                     &&
                    header_reg_arp.arp_packet.operation                 == 16'd1                    &&
                    header_reg_arp.arp_packet.target_protocol_address   == IPV4_ADDRESS 
                    ) begin
                    write_arp_event <= '1;
                end
            end
            ERROR_FRAME: begin
            end
            default: begin
                header_reg      <= 'x;
                byte_count      <= 'x;
                write_arp_event <= 'x;
            end
        endcase
    end
end

//--------Copy here to design--------
// fwft, no output register, 80 wide, 8 depth, register based.
rx_arp_event_fifo your_instance_name(
    .Reset(rst), //input Reset

    .Data({header_reg_arp.arp_packet.sender_hardware_address, header_reg_arp.arp_packet.sender_protocol_address}), //input [79:0] Data
    .WrClk(rx_mac_clk), //input WrClk
    .WrEn(write_arp_event), //input WrEn

    .Q(arp_event_data), //output [79:0] Q
    .RdClk(clk), //input RdClk
    .RdEn(arp_event_fifo_rd_en), //input RdEn

    .Empty(arp_event_fifo_empty), //output Empty
    .Full() //output Full
);
//--------Copy end-------------------

endmodule
