#!/bin/sh
# SRAM-only openFPGALoader helper for first-batch Pt V2 (xc7a100t).
# Never writes flash. Refuses a non-xc7a100t part.
set -eu

if [ "${1:-}" = "" ]; then
    echo "usage: $0 <file.bit>" >&2
    echo "SRAM only — will not --write-flash." >&2
    exit 1
fi

BIT=$1
case "$BIT" in
    *.bit|*.BIT) ;;
    *)
        echo "error: SRAM load requires a .bit path (got $BIT)" >&2
        exit 1
        ;;
esac
if [ ! -f "$BIT" ]; then
    echo "error: bitstream not found: $BIT" >&2
    exit 1
fi

for arg in "$@"; do
    case "$arg" in
        --write-flash|--write-sram=0|*.mcs|*.bin)
            echo "error: refusing flash/non-SRAM argument $arg" >&2
            exit 1
            ;;
    esac
done

PART=xc7a100tfgg484
echo "Programming FPGA SRAM (not flash)"
echo "  bit  : $BIT"
echo "  part : $PART"

# --detect prints the JTAG IDCODE / device. Refuse anything that is not 7a100t.
DETECT=$(openFPGALoader --detect 2>&1 || true)
echo "$DETECT"
echo "$DETECT" | grep -qi 'xc7a100t\|7a100t' || {
    echo "error: JTAG device is not xc7a100t (got):" >&2
    echo "$DETECT" >&2
    exit 1
}

openFPGALoader --fpga-part "$PART" --write-sram "$BIT"
echo "PROGRAM_OK  part=$PART  (SRAM, not flash)"
