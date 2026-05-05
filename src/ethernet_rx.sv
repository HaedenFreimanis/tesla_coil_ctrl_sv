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


typedef enum {
    IDLE,
    START_FRAME,
    READ_FRAME,
    XXX
} state_e;

state_e state, next;

always_ff @(posedge clk or negedge rstn) begin
    if (!rstn)  state <= IDLE;
    else        state <= next;
end

logic [12:0] read_ptr; // Should never move backwards
logic [12:0] frame_length;

logic [12:0] byte_counter;
logic [12:0] valid_byte_counter;

logic [7:0] frame_byte;
logic [2:0] frame_byte_valid;

logic no_frames;
logic read_frame_metadata;
logic [31:0] frame_metadata;

logic finished;

// We assume frames are at least 60 bytes.
always_comb begin
    case(state)
        IDLE: begin
            if (!no_frames)                     next = START_FRAME;
            else                                next = IDLE;                //@ loopback
        end
        START_FRAME: begin
                                                next = READ_FRAME;
        end
        READ_FRAME: begin
                                if (finished)   next = IDLE;
                                else            next = READ_FRAME;
        end
        default: next = XXX;
    endcase 
end

logic [479:0] header_reg; // Stores first 60 bytes of ethernet frame (mac does not ouput FCS)
ethernet_frame_arp_t header_reg_arp;
assign header_reg_arp = ethernet_frame_arp_t'(header_reg);

always_ff @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        read_ptr <= '0;
        frame_length <= '0;

        byte_counter <= '0;
        valid_byte_counter <= '0;

        frame_byte_valid <= '0;

        read_frame_metadata <= '0;

        finished <= '0;

        arp.arp_reply_requested <= '0;
        arp.sender_hardware_address <= '0;
        arp.sender_protocol_address <= '0;
    end else begin        
        read_frame_metadata <= '0;
        finished <= '0;

        arp.arp_reply_requested <= '0;
        arp.sender_hardware_address <= '0;
        arp.sender_protocol_address <= '0;
        case(next)
            IDLE: begin
            end
            START_FRAME: begin
                read_ptr <= frame_metadata[25:13];
                frame_length <= frame_metadata[12:0];

                byte_counter <= '0;
                valid_byte_counter <= '0;

                frame_byte_valid <= 3'b001;

                read_frame_metadata <= '1;
            end
            READ_FRAME: begin
                frame_byte_valid <= {frame_byte_valid[1:0], 1'b1};

                if (byte_counter < frame_length - 13'd1) begin
                    byte_counter <= byte_counter + 13'd1;
                    read_ptr <= read_ptr + 13'd1;
                end

                if (frame_byte_valid[2] && valid_byte_counter < frame_length - 13'd1) begin
                    valid_byte_counter <= valid_byte_counter + 13'd1;    
                end

                if (frame_byte_valid[2]) begin
                    
                    for (int i = 0; i < 60; i++) begin
                        if (valid_byte_counter == i) begin
                            header_reg[479-(i*8) -:8] <= frame_byte;
                        end
                    end

                    // Handling ARP Requests
                    // Entire ARP frame is 42 bytes
                    if (valid_byte_counter == 13'd43 &&
                        header_reg_arp.eth_hdr.dest_mac == 48'hFF_FF_FF_FF_FF_FF &&
                        header_reg_arp.eth_hdr.ethertype == 16'h08_06 &&
                        header_reg_arp.arp_packet.hardware_type == 16'h00_01 &&
                        header_reg_arp.arp_packet.protocol_type == 16'h08_00 &&
                        header_reg_arp.arp_packet.hardware_length == 8'd6 &&
                        header_reg_arp.arp_packet.protocol_length == 8'd4 &&
                        header_reg_arp.arp_packet.operation == 16'd1 &&
                        header_reg_arp.arp_packet.target_protocol_address == IPV4_ADDRESS) begin
                        arp.arp_reply_requested <= '1;
                        arp.sender_hardware_address <= header_reg_arp.arp_packet.sender_hardware_address;
                        arp.sender_protocol_address <= header_reg_arp.arp_packet.sender_protocol_address;
                    end

                        
                    if (valid_byte_counter >= 60) begin
                        // For processing frames larger than 60 bytes.
                        // For now, not needed
                        finished <= '1;
                    end
                end

            end
            default: begin
                read_ptr <= 'x;
                frame_length <= 'x;
                byte_counter <= 'x;
                valid_byte_counter <= 'x;
                frame_byte_valid <= 'x;
                read_frame_metadata <= 'x;
                finished <= 'x;

                arp.arp_reply_requested <= 'x;
                arp.sender_hardware_address <= 'x;
                arp.sender_protocol_address <= 'x;
            end
        endcase
    end
end






































logic [12:0] rx_write_pointer;
logic [12:0] rx_byte_counter;
logic [12:0] rx_read_pointer;
logic [25:0] rx_frame_metadata;
logic rx_metadata_valid;

ethernet_rx_FSM ethernet_rx_FSM (
    .rx_write_pointer (rx_write_pointer),
    .rx_byte_counter  (rx_byte_counter),
    .rx_frame_metadata(rx_frame_metadata),
    .rx_metadata_valid(rx_metadata_valid),
    .rx_mac_clk       (rx_mac_clk),
    .rstn             (rstn),
    .rx_mac_valid     (rx_mac_valid),
    .rx_mac_last      (rx_mac_last),
    .rx_mac_error     (rx_mac_error),
    .rx_read_pointer  (rx_read_pointer)
);

//--------Copy here to design--------
    // Data width = 32, depth = 128 (8192/64), no output register, first word fall through.
	ethernet_rx_buffer_position_length_fifo u_ethernet_rx_buffer_position_length_fifo(
		.Reset(rstn), //input Reset
		
        .Data({6'd0, rx_frame_metadata}), //input [31:0] Data
		.WrClk(rx_mac_clk), //input WrClk
        .WrEn(rx_metadata_valid), //input WrEn

		.Q(frame_metadata), //output [31:0] Q
		.RdClk(clk), //input RdClk
		.RdEn(read_frame_metadata), //input RdEn

		.Empty(no_frames), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [2:0] dont_care;
//--------Copy here to design--------
    // Data width = 16, depth = 2, no output register, first word fall through.
    // To pass read pointer from clk domain to rx_mac_clk domain.
	cdc_fifo_16bit u_cdc_fifo_16bit(
        .Reset(rstn), //input Reset

		.Data({3'd0, read_ptr}), //input [15:0] Data
		.WrClk(clk), //input WrClk
		.WrEn(1'b1), //input WrEn

		.Q({dont_care, rx_read_pointer}), //output [15:0] Q
		.RdClk(rx_mac_clk), //input RdClk
		.RdEn(1'b1), //input RdEn

		.Empty(), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [7:0] dont_care_2;
//--------Copy here to design--------
    // Data width = 16, depth = 8192, pipeline mode read.
    // (16 bit width to avoid read/write in same 16 bit chunk)
    sdpb_ethernet_rx_packetBuffer u_sdpb_ethernet_rx_packetBuffer(
        .clka(rx_mac_clk), //input clka
        .cea(rx_mac_valid), //input cea
        .ada(rx_write_pointer + rx_byte_counter), //input [12:0] ada
        .din({8'd0, rx_mac_data}), //input [15:0] din

        .clkb(clk), //input clkb
        .ceb(1'b1), //input ceb
        .adb(read_ptr), //input [12:0] adb
        .dout({dont_care_2, frame_byte}), //output [15:0] dout
        .oce(1'b1), //input oce (output clock enable for pipeline mode)
        .reset(rstn) //input reset (for output register apparently)
    );
//--------Copy end-------------------







endmodule