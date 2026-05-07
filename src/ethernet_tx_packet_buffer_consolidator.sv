module ethernet_tx_packet_buffer_consolidator
(   
	input logic rstn, clk,
    ethernet_packet_if.consumer packets_in[2],
    ethernet_packet_if.producer packet_out
);

logic rstn_clk;
Reset_Bridge u_Reset_Bridge(
	.external_rstn(rstn),
	.clock        (clk),
	.internal_rstn(rstn_clk)
);

assign packets_in[0].RdClk 		= clk;
assign packets_in[0].rstn_RdClk	= rstn_clk;
assign packets_in[1].RdClk 		= clk;
assign packets_in[1].rstn_RdClk = rstn_clk;

// Going to have to do some pipelining.
// I think remove the skid buffers from the frame ceators.
// Pipeline the frame_length_empty probably.
// The read enables coming out of here absoluetly need to be pipelined
// (pipeline packets_in[x].frame/length RdEn)

logic [7:0] 	selected_packet;
logic [1:0] 	frame_length_Empty;

logic [7:0] 	frame_data;
logic 			frame_RdEn;
logic [15:0]	frame_length;
logic 			frame_length_RdEn;
always_ff @(posedge clk or negedge rstn_clk) begin
	if (!rstn_clk) begin
		frame_length_Empty 				<= '1;
		frame_data 						<= '0;
		frame_length 					<= '0;
		packets_in[0].frame_RdEn 		<= '0;
		packets_in[0].frame_length_RdEn <= '0;
		packets_in[1].frame_RdEn 		<= '0;
		packets_in[1].frame_length_RdEn <= '0;
	end else begin
		frame_length_Empty <= {	packets_in[1].frame_length_Empty,
								packets_in[0].frame_length_Empty};

		frame_data 						<= '0;
		frame_length 					<= '0;
		packets_in[0].frame_RdEn 		<= '0;
		packets_in[0].frame_length_RdEn <= '0;
		packets_in[1].frame_RdEn 		<= '0;
		packets_in[1].frame_length_RdEn <= '0;
		unique case(selected_packet)
			8'd0: begin
				frame_data 	                    <= packets_in[0].frame_data;
				frame_length 	                <= packets_in[0].frame_length;
				packets_in[0].frame_RdEn 		<= frame_RdEn;
				packets_in[0].frame_length_RdEn <= frame_length_RdEn;
			end
			8'd1: begin
				frame_data                      <= packets_in[1].frame_data;
				frame_length 	                <= packets_in[1].frame_length;
				packets_in[1].frame_RdEn 		<= frame_RdEn;
				packets_in[1].frame_length_RdEn <= frame_length_RdEn;
			end
			default: begin
			end
		endcase
	end
end


typedef enum {
    WAIT_FOR_PACKET,
    SELECT_FRAME,
    GET_BYTES_TO_TRANSFER,
	WAIT_FOR_ROOM,
    TRANSFER_FRAME,
    FINISH_FRAME,
    XXX
} state_e;

state_e state, next;

always_ff @(posedge clk or negedge rstn_clk) begin
    if (!rstn_clk) 	state <= WAIT_FOR_PACKET;
    else         	state <= next;
end

logic [15:0] bytes_to_transfer;
logic [12:0] out_frame_WrNum_reg;

logic [4:0] frame_data_valid;
logic [4:0] frame_length_valid;

logic all_frame_length_Empty;
assign all_frame_length_Empty = frame_length_Empty[0] &
								frame_length_Empty[1];
always_comb begin
    case(state)
        WAIT_FOR_PACKET: begin
            if(!all_frame_length_Empty)     	next = SELECT_FRAME;
            else                            	next = WAIT_FOR_PACKET;	//@ loopback
        end 
        SELECT_FRAME: begin
                                            	next = GET_BYTES_TO_TRANSFER;
        end
        GET_BYTES_TO_TRANSFER: begin
			if (frame_length_valid[4])			next = WAIT_FOR_ROOM;
			else								next = GET_BYTES_TO_TRANSFER; //@ loopback
        end
		WAIT_FOR_ROOM: begin
			if ((13'd4096 - out_frame_WrNum_reg) > 
				bytes_to_transfer + 16'd64)		next = TRANSFER_FRAME;
			else								next = WAIT_FOR_ROOM;	//@ loopback
		end
        TRANSFER_FRAME: begin
            if (!frame_data_valid[4] && 
				bytes_to_transfer == 16'd0) 	next = FINISH_FRAME;
            else                            	next = TRANSFER_FRAME;  //@ loopback
        end
        FINISH_FRAME: begin
                                            	next = WAIT_FOR_PACKET;
        end
        default: next = XXX;
    endcase
end


logic [7:0] out_frame_data;
logic out_frame_WrEn;

logic [15:0] out_frame_length;
logic out_frame_length_WrEn;


always_ff @(posedge clk or negedge rstn_clk) begin
    if (!rstn_clk) begin
        out_frame_data          <= '0;
        out_frame_WrEn          <= '0;
        out_frame_length        <= '0;
        out_frame_length_WrEn   <= '0;
        frame_length_RdEn       <= '0;
        frame_RdEn              <= '0;

		selected_packet			<= '0;
        bytes_to_transfer       <= '0;

		frame_data_valid 		<= '0;
		frame_length_valid		<= '0;
    end else begin
        out_frame_data          <= '0;
        out_frame_WrEn          <= '0;
        out_frame_length        <= '0;
        out_frame_length_WrEn   <= '0;
        frame_length_RdEn       <= '0;
        frame_RdEn              <= '0;

		frame_data_valid[4:1] 	<= frame_data_valid[3:0];
		frame_data_valid[0] 	<= '0;
		frame_length_valid[4:1]	<= frame_length_valid[3:0];
		frame_length_valid[0]	<= '0;
        case(next)
            WAIT_FOR_PACKET: begin
                bytes_to_transfer       <= '0;
            end 
            SELECT_FRAME: begin
				frame_length_RdEn 		<= '1;
				frame_length_valid[0] 	<= '1;
                // Highest priority packet is the last if statement.
				if (!frame_length_Empty[0]) begin
					selected_packet <= 8'd0;
				end
				if (!frame_length_Empty[1]) begin
					selected_packet <= 8'd1;
				end
            end
            GET_BYTES_TO_TRANSFER: begin
            end
			WAIT_FOR_ROOM: begin
				if (frame_length_valid[4]) bytes_to_transfer <= frame_length;
            end
            TRANSFER_FRAME: begin
				if (bytes_to_transfer > 0) begin
					frame_RdEn <= '1;
					frame_data_valid[0] <= '1;
					bytes_to_transfer <= bytes_to_transfer - 16'd1;
				end

				if (frame_data_valid[4]) begin
					out_frame_data <= frame_data;
					out_frame_WrEn <= '1;
				end

				// if (!frame_data_valid[4] && bytes_to_transfer == 16'd0) begin
				// 	out_frame_length <= frame_length;
				// 	out_frame_length_WrEn <= '1;
				// end
            end
            FINISH_FRAME: begin
                out_frame_length <= frame_length;
                out_frame_length_WrEn <= '1;
            end
            default: begin
                out_frame_data          <= 'x;
                out_frame_WrEn          <= 'x;
                out_frame_length        <= 'x;
                out_frame_length_WrEn   <= 'x;
                frame_length_RdEn       <= 'x;
                frame_RdEn              <= 'x;

				selected_packet			<= 'x;	
                bytes_to_transfer       <= 'x;

				frame_data_valid 		<= 'x;
				frame_length_valid		<= 'x;
            end
        endcase
    end
end





logic [12:0] out_frame_WrNum;
always_ff @(posedge clk or negedge rstn_clk) begin
	if (!rstn_clk) 	out_frame_WrNum_reg <= 13'd4096;
	else			out_frame_WrNum_reg <= out_frame_WrNum;
end



logic [7:0] buffer_data_1;
logic buffer_RdEn_1;
logic buffer_Empty_1;
//--------Copy here to design--------
	// Depth 4096, width 8, Output Register, Standard FIFO
	// Store packets.
	packet_buffer_fifo u_packet_buffer_fifo(
		.Reset(~rstn), //input Reset

		.Data(out_frame_data), //input [7:0] Data
		.Wnum(out_frame_WrNum), //output [12:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(out_frame_WrEn), //input WrEn


		.Q(buffer_data_1), //output [7:0] Q
		.Rnum(), //output [12:0] Rnum
		.RdClk(packet_out.RdClk), //input RdClk
		.RdEn(buffer_RdEn_1), //input RdEn


		.Empty(buffer_Empty_1), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [15:0] buffer_data_2;
logic buffer_RdEn_2;
logic buffer_Empty_2;
//--------Copy here to design--------
	// Depth 128, width 16, Output Register, Standard FIFO
	// Store length of each packet.
	packet_buffer_length_fifo u_packet_buffer_length_fifo(
		.Reset(~rstn), //input Reset

		.Data(out_frame_length), //input [15:0] Data
		.Wnum(), //output [3:0] Wnum
		.WrClk(clk), //input WrClk
		.WrEn(out_frame_length_WrEn), //input WrEn


		.Q(buffer_data_2), //output [15:0] Q
		.Rnum(), //output [7:0] Rnum
		.RdClk(packet_out.RdClk), //input RdClk
		.RdEn(buffer_RdEn_2), //input RdEn


		.Empty(buffer_Empty_2), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [5:0] skid_Wnum_1;
logic [5:0] skid_Wnum_1_reg;
logic skid_WrEn_1;
logic [1:0] delay_pipe_1;
assign buffer_RdEn_1 = (!buffer_Empty_1 & // This is terrible. Needs pipeline on Wnum and empty
						skid_Wnum_1_reg < 6'd16);
assign skid_WrEn_1 = delay_pipe_1[1];	

always_ff @(posedge packet_out.RdClk or negedge packet_out.rstn_RdClk) begin
	if (!packet_out.rstn_RdClk) begin
		delay_pipe_1 <= '0;
		skid_Wnum_1_reg <= '0;
	end else begin
		delay_pipe_1 <= {delay_pipe_1[0], buffer_RdEn_1};
		skid_Wnum_1_reg <= skid_Wnum_1;
	end
end

//--------Copy here to design--------
	// Depth 32, Width 8, No Output Register, First-Word-Fall-Through
	skid_fifo_sc_8bit u_skid_fifo_sc_packet(
		.Reset(~packet_out.rstn_RdClk), //input Reset
		.Clk(packet_out.RdClk), //input Clk

		.Data(buffer_data_1), //input [7:0] Data
		.Wnum(skid_Wnum_1), //output [5:0] Wnum
		.WrEn(skid_WrEn_1), //input WrEn

		.Q(packet_out.frame_data), //output [7:0] Q
		.RdEn(packet_out.frame_RdEn), //input RdEn

		.Empty(), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------

logic [5:0] skid_Wnum_2;
logic [5:0] skid_Wnum_2_reg;
logic skid_WrEn_2;
logic [1:0] delay_pipe_2;
assign buffer_RdEn_2 = (!buffer_Empty_2 & // This is terrible. Needs pipeline on Wnum and empty
						skid_Wnum_2_reg < 6'd16);
assign skid_WrEn_2 = delay_pipe_2[1];	

always_ff @(posedge packet_out.RdClk or negedge packet_out.rstn_RdClk) begin
	if (!packet_out.rstn_RdClk) begin
		delay_pipe_2 <= '0;
		skid_Wnum_2_reg <= '0;
	end else begin
		delay_pipe_2 <= {delay_pipe_2[0], buffer_RdEn_2};
		skid_Wnum_2_reg <= skid_Wnum_2;
	end
end

//--------Copy here to design--------
	// Depth 32, Width 16, No Output Register, First-Word-Fall-Through
	skid_fifo_sc_16bit u_skid_fifo_sc_packet_length(
		.Reset(~packet_out.rstn_RdClk), //input Reset
		.Clk(packet_out.RdClk), //input Clk

		.Data(buffer_data_2), //input [15:0] Data
		.Wnum(skid_Wnum_2), //output [5:0] Wnum
		.WrEn(skid_WrEn_2), //input WrEn

		.Q(packet_out.frame_length), //output [15:0] Q
		.RdEn(packet_out.frame_length_RdEn), //input RdEn

		.Empty(packet_out.frame_length_Empty), //output Empty
		.Full() //output Full
	);
//--------Copy end-------------------




endmodule