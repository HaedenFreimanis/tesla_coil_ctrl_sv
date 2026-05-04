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