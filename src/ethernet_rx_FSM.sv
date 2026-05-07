module ethernet_rx_FSM(
    output logic [12:0] rx_write_pointer,
    output logic [12:0] rx_byte_counter,
    output logic [25:0] rx_frame_metadata,
    output logic rx_metadata_valid,

    input logic rx_mac_clk, rstn,
    input logic rx_mac_valid, rx_mac_last, rx_mac_error,
    input logic [12:0] rx_read_pointer
);


logic rstn_rx_mac_clk_domain;
Reset_Bridge u_Reset_Bridge (
    .external_rstn(rstn),
    .clock(rx_mac_clk),
    .internal_rstn(rstn_rx_mac_clk_domain)
);


typedef enum {
    IDLE,
    RECEIVE_FRAME,
    ABORT_FRAME,
    FINISH_FRAME,
    WRITE_METADATA,
    XXX
} state_e;

state_e state, next;

always_ff @(posedge rx_mac_clk or negedge rstn_rx_mac_clk_domain) begin
    if (!rstn_rx_mac_clk_domain)    state <= IDLE;
    else                            state <= next;
end

logic is_full;
always_comb begin
    is_full = (rx_read_pointer == rx_write_pointer + rx_byte_counter + 1);
    case(state)
        IDLE: begin
            if ((rx_mac_valid && rx_mac_last) || is_full)       next = ABORT_FRAME;         // Single byte frame, abort.
            else if (rx_mac_valid)                              next = RECEIVE_FRAME;
            else                                                next = IDLE;                //@ loopback
        end 
        RECEIVE_FRAME: begin
            if ((rx_mac_last && rx_mac_error) || is_full)       next = ABORT_FRAME;
            else if (rx_mac_last)                               next = FINISH_FRAME;
            else                                                next = RECEIVE_FRAME;        //@ loopback
        end
        ABORT_FRAME: begin
            if (!rx_mac_valid)                                  next = IDLE;
            else                                                next = ABORT_FRAME;         //@ loopback
        end
        FINISH_FRAME: begin
                                                                next = WRITE_METADATA;
        end
        WRITE_METADATA: begin
                                                                next = IDLE;
        end         
        default: next = XXX;
    endcase
end

always_ff @(posedge rx_mac_clk or negedge rstn_rx_mac_clk_domain) begin
    if (!rstn_rx_mac_clk_domain) begin
        rx_write_pointer <= 1;
        rx_byte_counter <= '0;
        rx_frame_metadata <= '0;
        rx_metadata_valid <= '0;
    end else begin
        rx_metadata_valid <= '0;
        case(next)
            IDLE: begin
                rx_byte_counter <= '0;
                rx_frame_metadata <= '0;
            end 
            RECEIVE_FRAME: begin
                if (rx_mac_valid) begin
                    rx_byte_counter <= rx_byte_counter + 13'd1;
                end
            end
            ABORT_FRAME: begin
            end
            FINISH_FRAME: begin
                rx_byte_counter <= rx_byte_counter + 13'd1;
            end
            WRITE_METADATA: begin
                rx_metadata_valid <= '1;
                rx_frame_metadata <= {rx_write_pointer, rx_byte_counter};
                rx_write_pointer <= rx_write_pointer + rx_byte_counter;
            end
            default: {rx_write_pointer, rx_byte_counter, rx_frame_metadata, rx_metadata_valid} <= 'x;
        endcase
    end
end





endmodule