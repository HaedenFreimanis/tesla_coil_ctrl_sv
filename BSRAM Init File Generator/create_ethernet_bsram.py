from bitstring import Bits, BitArray


# Ethernet Frame
destination_mac = Bits(uint=0xD8_BB_C1_CC_34_53, length=48)
source_mac      = Bits(uint=0x00_11_22_33_44_55, length=48)
ethertype       = Bits(uint=0x0800, length=16)  # IPv4

# IPv4 Header
IPv4_version                = Bits(uint=4, length=4)
IPv4_IHL                    = Bits(uint=5, length=4)
IPv4_DSCP                   = Bits(uint=0, length=6)
IPv4_ECN                    = Bits(bin='00', length=2)
IPv4_total_length           = Bits(uint=576, length=16)
IPv4_identification         = Bits(uint=0xDEAD, length=16)
IPv4_flags                  = Bits(bin='010', length=3)
IPv4_fragment_offset        = Bits(uint=0, length=13)
IPv4_time_to_live           = Bits(uint=64, length=8)
IPv4_protocol               = Bits(uint=17, length=8) # UDP
IPv4_header_checksum        = Bits(uint=0, length=16)
IPv4_source_address         = Bits(uint=(10 << 24) + (0 << 16) + (0 << 8) + (124 << 0), length=32)
IPv4_destination_address    = Bits(uint=(10 << 24) + (0 << 16) + (0 << 8) + (114 << 0), length=32)

# UDP Packet
UDP_source_port         = Bits(uint=50000, length=16)
UDP_destination_port    = Bits(uint=50000, length=16)
UDP_length              = Bits(uint=556, length=16)
UDP_checksum            = Bits(uint=0, length=16)
UDP_data                = Bits(uint=0xAA_BB_CC_DD_EE_FF, length=(556-8)*8)




Ethernet_frame = BitArray()
Ethernet_frame.append(destination_mac)
Ethernet_frame.append(source_mac)
Ethernet_frame.append(ethertype)




IPv4_header = BitArray()
IPv4_header.append(IPv4_version)
IPv4_header.append(IPv4_IHL)
IPv4_header.append(IPv4_DSCP)
IPv4_header.append(IPv4_ECN)
IPv4_header.append(IPv4_total_length)
IPv4_header.append(IPv4_identification)
IPv4_header.append(IPv4_flags)
IPv4_header.append(IPv4_fragment_offset)
IPv4_header.append(IPv4_time_to_live)
IPv4_header.append(IPv4_protocol)
IPv4_header.append(IPv4_header_checksum)
IPv4_header.append(IPv4_source_address)
IPv4_header.append(IPv4_destination_address)

ones_complement_sum = 0
for i in range(0, len(IPv4_header), 16):
    ones_complement_sum += IPv4_header[i:i+16].uint

while (ones_complement_sum >> 16) > 0:
    ones_complement_sum = (ones_complement_sum & 0xFFFF) + (ones_complement_sum >> 16)

IPv4_header_checksum = Bits(uint=(~ones_complement_sum) & 0xFFFF, length=16)
IPv4_header[80:96] = IPv4_header_checksum




UDP_packet = BitArray()
UDP_packet.append(UDP_source_port)
UDP_packet.append(UDP_destination_port)
UDP_packet.append(UDP_length)
UDP_packet.append(UDP_checksum)
UDP_packet.append(UDP_data)



Ethernet_packet = BitArray()
Ethernet_packet.append(Ethernet_frame)
Ethernet_packet.append(IPv4_header)
Ethernet_packet.append(UDP_packet)

print("Ethernet Frame Length (bytes):", len(Ethernet_frame)/8)
print("IPv4 Header Length (bytes):", len(IPv4_header)/8)
print("UDP Packet Length (bytes):", len(UDP_packet)/8)

print(f"Ethernet Packet Length (bytes): {len(Ethernet_packet.tobytes())}")

with open("ethernet_frame_bsram.mi", "w") as f:
    f.write("#File_format=Hex\n#Address_depth=2048\n#Data_width=8\n")
    for byte in Ethernet_packet.tobytes():
        f.write(f"{byte:02X}\n")

    # Pad the rest of the memory with zeros
    padding_bytes = 2048 - len(Ethernet_packet.tobytes())
    for i in range(padding_bytes):
        if (i < padding_bytes - 1):
            f.write("00\n")
        else:
            f.write("00")  # No newline at the end of the file
