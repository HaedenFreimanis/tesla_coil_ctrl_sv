interface ethernet_packet_if;
    logic [7:0] frame_data;
    logic frame_RdClk;
    logic frame_RdEn;

    logic [15:0] frame_length;
    logic frame_length_RdClk;
    logic frame_length_RdEn;
    logic frame_length_Empty;

    modport producer (
        output  frame_data,
        input   frame_RdClk,
        input   frame_RdEn,

        output  frame_length,
        input   frame_length_RdClk,
        input   frame_length_RdEn,
        output  frame_length_Empty
    );

    modport consumer (
        input   frame_data,
        output  frame_RdClk,
        output  frame_RdEn,

        input   frame_length,
        output  frame_length_RdClk,
        output  frame_length_RdEn,
        input   frame_length_Empty
    );
endinterface

// Intended Useage
// arp_reply_requested goes high for 1 clock cycle when a valid arp request is received
// While arp_reply_request is high, sender hardware and protocol address are valid,
// and and ARP reply should be transmitted.
interface arp_if;
    logic arp_reply_requested;

    logic [47:0] sender_hardware_address;
    logic [31:0] sender_protocol_address;

    modport producer (
        output arp_reply_requested,

        output sender_hardware_address,
        output sender_protocol_address
    );

    modport consumer (
        input arp_reply_requested,

        input sender_hardware_address,
        input sender_protocol_address
    );
endinterface


