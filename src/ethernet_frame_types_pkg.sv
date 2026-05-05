package ethernet_frame_types_pkg;



typedef struct packed {
	logic [47:0] 	dest_mac;
	logic [47:0] 	src_mac;
	logic [15:0] 	ethertype;
} eth_hdr_t;



typedef struct packed {
    logic [15:0] 	hardware_type;
    logic [15:0] 	protocol_type;
    logic [7:0] 	hardware_length;
    logic [7:0] 	protocol_length;
    logic [15:0] 	operation;
    logic [47:0] 	sender_hardware_address;
    logic [31:0] 	sender_protocol_address;
    logic [47:0] 	target_hardware_address;
    logic [31:0] 	target_protocol_address;
} arp_packet_t;

typedef struct packed {
	logic [3:0] 	version;
	logic [3:0] 	ihl;
	logic [5:0] 	dscp;
	logic [1:0] 	ecn;
	logic [15:0] 	total_length;
	logic [15:0] 	identification;
	logic [2:0] 	flags;
	logic [12:0] 	fragment_offset;
	logic [7:0] 	ttl;
	logic [7:0] 	protocol;
	logic [15:0] 	header_checksum;
	logic [31:0] 	src_address;
	logic [31:0] 	dest_address;
} ipv4_hdr_t;



typedef struct packed {
	logic [15:0] 	src_port;
	logic [15:0] 	dest_port;
	logic [15:0] 	length;
	logic [15:0] 	checksum;
} udp_hdr_t;



// 60 bytes. (min size 64, -4 because MAC handles 4 byte FCS)
typedef struct packed {
	eth_hdr_t 		eth_hdr;
	arp_packet_t	arp_packet;
	logic [143:0]	padding;
} ethernet_frame_arp_t;

typedef struct packed {
	eth_hdr_t		eth_hdr;
	ipv4_hdr_t		ipv4_hdr;
	udp_hdr_t		udp_hdr;
	logic [175:0]	udp_data;
} ethernet_frame_ipv4_udp_t;









endpackage