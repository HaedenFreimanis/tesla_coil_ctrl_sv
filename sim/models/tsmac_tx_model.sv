// Behavioral model of the Gowin Triple Speed Ethernet MAC's user TX interface
// (IPUG538 section 2.3.2, Figure 2-16 / 2-17). Simulation only.
//
//   - tx_mac_ready is low while idle. When tx_mac_valid rises the MAC sends
//     preamble/SFD for PRE cycles with ready low; the first byte must already
//     be on tx_mac_data and is held there.
//   - Then a byte is taken on every cycle with tx_mac_ready high: every cycle
//     at 1000 Mbps (ready_period = 1), one cycle in ten at 100 Mbps
//     (ready_period = 10). The IP has no buffer, so the user side has to keep
//     up.
//   - The byte taken with tx_mac_last high ends the frame; ready drops on the
//     next edge and the MAC waits IFG cycles before looking at valid again.
//
// Protocol errors are counted in `errors` (the testbench adds them to its own):
//   - tx_mac_valid dropping before the frame's last byte was taken
//   - X on tx_mac_valid, or on data/last when a byte is taken
//   - a frame running past MAX_BYTES without tx_mac_last
//
// The testbench sees accepted bytes as (tx_mac_valid && tx_mac_ready) at
// posedge tx_mac_clk.
`timescale 1ns/1ps

module tsmac_tx_model #(
    parameter int PRE       = 8,     // preamble + SFD
    parameter int IFG       = 12,
    parameter int MAX_BYTES = 1600
) (
    input   logic       tx_mac_clk,
    input   logic       arst,

    input   logic [7:0] tx_mac_data,
    input   logic       tx_mac_valid,
    input   logic       tx_mac_last,
    output  logic       tx_mac_ready
);

int ready_period = 1;   // set by the testbench: 1 = 1000 Mbps, 10 = 100 Mbps
int errors = 0;
int frames = 0;

localparam int M_IDLE = 0, M_PRE = 1, M_DATA = 2, M_IFG = 3;
int st = M_IDLE;
int cnt = 0;
int phase = 0;
int nbytes = 0;

task automatic fail(input string msg);
    errors++;
    if (errors <= 25) $display("MAC ERROR @%0t (frame %0d, byte %0d): %s", $time, frames, nbytes, msg);
endtask

always @(posedge tx_mac_clk or posedge arst) begin
    if (arst) begin
        tx_mac_ready <= 0;
        st     = M_IDLE;
        cnt    = 0;
        nbytes = 0;
    end else begin
        if (tx_mac_valid === 1'bx) fail("X on tx_mac_valid");
        case (st)
            M_IDLE: begin
                if (tx_mac_valid === 1'b1) begin
                    st     = M_PRE;
                    cnt    = PRE;
                    nbytes = 0;
                end
            end
            M_PRE: begin
                if (tx_mac_valid !== 1'b1) begin
                    fail("tx_mac_valid dropped during preamble");
                    st = M_IDLE;
                end else begin
                    cnt--;
                    if (cnt == 0) begin
                        st    = M_DATA;
                        phase = 0;
                        tx_mac_ready <= 1;
                    end
                end
            end
            M_DATA: begin
                if (tx_mac_valid !== 1'b1) begin
                    fail("tx_mac_valid dropped mid-frame (before tx_mac_last was taken)");
                    tx_mac_ready <= 0;
                    frames++;
                    st  = M_IFG;
                    cnt = IFG;
                end else begin
                    if (tx_mac_ready) begin
                        if ((^{tx_mac_data, tx_mac_last}) === 1'bx)
                            fail("X on tx_mac_data/tx_mac_last while a byte is taken");
                        nbytes++;
                        if (nbytes == MAX_BYTES) fail("frame too long, no tx_mac_last");
                    end
                    if (tx_mac_ready && tx_mac_last) begin
                        tx_mac_ready <= 0;
                        frames++;
                        st  = M_IFG;
                        cnt = IFG;
                    end else begin
                        phase = (phase + 1) % ready_period;
                        tx_mac_ready <= (phase == 0);
                    end
                end
            end
            M_IFG: begin
                cnt--;
                if (cnt == 0) st = M_IDLE;
            end
            default: st = M_IDLE;
        endcase
    end
end

endmodule
