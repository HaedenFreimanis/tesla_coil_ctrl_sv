#!/usr/bin/env bash
# Ethernet TX testbenches. Run from WSL (needs iverilog and verilator):
#
#   ./run.sh               everything below
#   ./run.sh lint          Verilator lint of axis_packet_arbiter and tx_adc_data
#   ./run.sh arbiter       axis_packet_arbiter                       (Icarus)
#   ./run.sh tx            tx_adc_data with the behavioral FIFO model (Verilator)
#   ./run.sh fifo          adc_fifo contract test: behavioral model and the real
#                          Gowin netlist adc_fifo.vo + prim_sim.v    (Icarus)
#   ./run.sh fwft          fifo_reg_to_fwft in front of the packet_buffer_fifo
#                          netlist (output registers -> FWFT), and in front
#                          of its behavioral model                   (Icarus)
#   ./run.sh rxm           rx_manager + behavioral rx_arp_event_fifo, fed by
#                          a model of the TSMAC RX interface      (Verilator)
#   ./run.sh arp           tx_arp_response fed through the behavioral
#                          rx_arp_event_fifo                      (Verilator)
#   ./run.sh io            ethernet_io end to end (ADC + ARP over the arbiter
#                          and tx_manager, rx_manager) with a stand-in MAC
#                          and behavioral Gowin FIFOs             (Verilator)
#   ./run.sh txm           tx_manager + packet_buffer_fifo netlist into a model
#                          of the TSMAC TX interface                 (Icarus)
#
# Extra args after the target are passed to the simulation, e.g.
#   ./run.sh tx +seed=5 +vcd
# Logs and waveforms (+vcd) land in sim/build/; view waveforms with gtkwave.
#
# Why two simulators: Icarus can't parse the '{default: ...} array resets in
# tx_adc_data, and Verilator can't run Gowin's prim_sim.v (assign/deassign), so
# the netlist is checked on its own by tb_adc_fifo, which also shows the
# behavioral model used by the tx test follows the same contract.
set -uo pipefail

SIM="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SIM/../src"
BUILD="$SIM/build"
GOWIN_SIMLIB="${GOWIN_SIMLIB:-/mnt/c/Gowin/Gowin_V1.9.12.04_x64/IDE/simlib/gw5a}"

PKGS=("$SRC/ethernet/ethernet_parameters_pkg.sv" "$SRC/ethernet/ethernet_frame_types_pkg.sv")
ARB="$SRC/util/axis_packet_arbiter.sv"
TX="$SRC/ethernet/tx/tx_adc_data.sv"
FIFO_MODEL="$SIM/models/adc_fifo_model.sv"
FIFO_NETLIST=("$GOWIN_SIMLIB/prim_sim.v" "$SRC/ip/gowin_fifo/adc_fifo/adc_fifo.vo")
FWFT="$SRC/util/fifo_reg_to_fwft.sv"
TXM=("$SRC/ethernet/tx/tx_manager.sv" "$SRC/util/gray_counter.sv" "$SRC/util/gray_to_bin.sv"
     "$SRC/reset/reset_sync.sv")
MAC_MODEL="$SIM/models/tsmac_tx_model.sv"
RXM=("$SRC/ethernet/rx/rx_manager.sv" "$SRC/reset/reset_sync_async.sv")
ARP_EVT_MODEL="$SIM/models/rx_arp_event_fifo_model.sv"
PKT_NETLIST=("$GOWIN_SIMLIB/prim_sim.v" "$SRC/ip/gowin_fifo/packet_buffer_fifo/fifo_top/packet_buffer_fifo.vo")

VERILATOR_SIM=(verilator --binary --timing -j 0 --timescale 1ns/1ps
               -Wno-fatal -Wno-lint -Wno-style)

# Verilator ignores $urandom(seed); its RNG is seeded with +verilator+seed+N.
seed_args() {
    local a
    for a in "$@"; do
        echo "$a"
        [[ $a == +seed=* ]] && echo "+verilator+seed+${a#+seed=}"
    done
}

mkdir -p "$BUILD"
cd "$BUILD"

failed=()

# check <name> <command...>: run a simulation, keep its log, pass on a PASS line.
check() {
    local name=$1; shift
    echo "=== $name"
    "$@" 2>&1 | tee "$BUILD/$name.log"
    grep -q '^PASS' "$BUILD/$name.log" || failed+=("$name")
}

# Warnings are printed but don't fail the run; only lint errors do.
# (tx_adc_data currently shows WIDTHEXPAND on the 16->20 bit checksum adds,
# which zero-extend correctly.)
LINT=(verilator --lint-only -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-EOFNEWLINE
      -Wno-TIMESCALEMOD -Wno-PINCONNECTEMPTY)
lint() {
    echo "=== lint"
    "${LINT[@]}" --top-module axis_packet_arbiter "$ARB" || failed+=(lint_arbiter)
    "${LINT[@]}" --top-module tx_adc_data "${PKGS[@]}" "$FIFO_MODEL" "$TX" || failed+=(lint_tx_adc_data)
    "${LINT[@]}" --top-module fifo_reg_to_fwft "$FWFT" || failed+=(lint_fifo_reg_to_fwft)
}

arbiter() {
    iverilog -g2012 -o arbiter.vvp "$SIM/tb_axis_packet_arbiter.sv" "$ARB" 2>&1 \
        | grep -v 'constant selects in always_\* processes' || true
    check arbiter vvp -n arbiter.vvp "$@"
}

tx() {
    "${VERILATOR_SIM[@]}" --top-module tb_tx_adc_data -Mdir tx_obj -o tx_sim \
        "${PKGS[@]}" "$FIFO_MODEL" "$TX" "$SIM/tb_tx_adc_data.sv" > tx_build.log 2>&1 \
        || { cat tx_build.log; failed+=(tx_build); return; }
    # Verilator ignores $urandom(seed); its RNG is seeded with +verilator+seed+N.
    local args=() a
    for a in "$@"; do
        args+=("$a")
        [[ $a == +seed=* ]] && args+=("+verilator+seed+${a#+seed=}")
    done
    check tx_adc_data ./tx_obj/tx_sim "${args[@]}"
}

fifo() {
    iverilog -g2012 -o fifo_model.vvp -s tb_adc_fifo "$SIM/tb_adc_fifo.sv" "$FIFO_MODEL"
    check adc_fifo_model vvp -n fifo_model.vvp "$@"
    if [ -f "$GOWIN_SIMLIB/prim_sim.v" ]; then
        iverilog -g2012 -o fifo_netlist.vvp -s tb_adc_fifo "$SIM/tb_adc_fifo.sv" "${FIFO_NETLIST[@]}"
        check adc_fifo_netlist vvp -n fifo_netlist.vvp "$@"
    else
        echo "!!! $GOWIN_SIMLIB/prim_sim.v not found; set GOWIN_SIMLIB. Skipping netlist test."
        failed+=(adc_fifo_netlist)
    fi
}

fwft() {
    if [ ! -f "$GOWIN_SIMLIB/prim_sim.v" ]; then
        echo "!!! $GOWIN_SIMLIB/prim_sim.v not found; set GOWIN_SIMLIB. Skipping fwft test."
        failed+=(fifo_reg_to_fwft)
        return
    fi
    iverilog -g2012 -o fwft.vvp -s tb_fifo_reg_to_fwft \
        "$SIM/tb_fifo_reg_to_fwft.sv" "$FWFT" "${PKT_NETLIST[@]}"
    check fifo_reg_to_fwft vvp -n fwft.vvp "$@"
    # Same contract test on the behavioral model the ethernet_io test uses.
    iverilog -g2012 -o fwft_model.vvp -s tb_fifo_reg_to_fwft \
        "$SIM/tb_fifo_reg_to_fwft.sv" "$FWFT" "$SIM/models/packet_buffer_fifo_model.sv"
    check fifo_reg_to_fwft_model vvp -n fwft_model.vvp "$@"
}

# TXM_SRC=<file> swaps in another tx_manager (e.g. a candidate fix) for txm.
txm() {
    if [ ! -f "$GOWIN_SIMLIB/prim_sim.v" ]; then
        echo "!!! $GOWIN_SIMLIB/prim_sim.v not found; set GOWIN_SIMLIB. Skipping tx_manager test."
        failed+=(tx_manager)
        return
    fi
    local txm_files=("${TXM[@]}")
    [ -n "${TXM_SRC:-}" ] && txm_files[0]="$TXM_SRC"
    iverilog -g2012 -o txm.vvp -s tb_tx_manager \
        "$SIM/tb_tx_manager.sv" "$MAC_MODEL" "${txm_files[@]}" "$FWFT" "${PKT_NETLIST[@]}" \
        || { failed+=(tx_manager_build); return; }
    check tx_manager vvp -n txm.vvp "$@"
}

# RXM_SRC=<file> swaps in another rx_manager. Verilator, because Icarus gets
# the widths of nested packed-struct members wrong (rx_manager's ARP fields).
rxm() {
    local rxm_files=("${RXM[@]}")
    [ -n "${RXM_SRC:-}" ] && rxm_files[0]="$RXM_SRC"
    "${VERILATOR_SIM[@]}" --top-module tb_rx_manager -Mdir rx_obj -o rx_sim \
        "${PKGS[@]}" "$ARP_EVT_MODEL" "${rxm_files[@]}" "$SIM/tb_rx_manager.sv" > rx_build.log 2>&1 \
        || { cat rx_build.log; failed+=(rx_manager_build); return; }
    local args=() a
    for a in "$@"; do
        args+=("$a")
        [[ $a == +seed=* ]] && args+=("+verilator+seed+${a#+seed=}")
    done
    check rx_manager ./rx_obj/rx_sim "${args[@]}"
}

arp() {
    "${VERILATOR_SIM[@]}" --top-module tb_tx_arp_response -Mdir arp_obj -o arp_sim \
        "${PKGS[@]}" "$ARP_EVT_MODEL" "$SRC/ethernet/tx/tx_arp_response.sv" \
        "$SIM/tb_tx_arp_response.sv" > arp_build.log 2>&1 \
        || { cat arp_build.log; failed+=(tx_arp_response_build); return; }
    check tx_arp_response ./arp_obj/arp_sim $(seed_args "$@")
}

io() {
    "${VERILATOR_SIM[@]}" --top-module tb_ethernet_io -Mdir io_obj -o io_sim \
        "${PKGS[@]}" "$FIFO_MODEL" "$SIM/models/packet_buffer_fifo_model.sv" "$ARP_EVT_MODEL" \
        "$MAC_MODEL" "$SIM/models/tsmac_stub.sv" \
        "$SRC/ethernet/ethernet_io.sv" "$TX" "$SRC/ethernet/tx/tx_arp_response.sv" "$ARB" \
        "${TXM[@]}" "$FWFT" "${RXM[@]}" \
        "$SIM/tb_ethernet_io.sv" > io_build.log 2>&1 \
        || { cat io_build.log; failed+=(ethernet_io_build); return; }
    check ethernet_io ./io_obj/io_sim $(seed_args "$@")
}

target="${1:-all}"
shift || true
case "$target" in
    all)     lint; arbiter "$@"; tx "$@"; fifo "$@"; fwft "$@"; txm "$@"; rxm "$@"; arp "$@"; io "$@" ;;
    lint)    lint ;;
    arbiter) arbiter "$@" ;;
    tx)      tx "$@" ;;
    fifo)    fifo "$@" ;;
    fwft)    fwft "$@" ;;
    txm)     txm "$@" ;;
    rxm)     rxm "$@" ;;
    arp)     arp "$@" ;;
    io)      io "$@" ;;
    *) echo "unknown target: $target (all|lint|arbiter|tx|fifo|fwft|txm|rxm|arp|io)"; exit 2 ;;
esac

echo
if [ ${#failed[@]} -eq 0 ]; then
    echo "ALL PASSED"
else
    echo "FAILED: ${failed[*]}"
    exit 1
fi
