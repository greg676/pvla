#!/bin/sh
# SRAM-only openFPGALoader helper for Alchitry Au V2 (xc7a35t).
# Never writes flash. Refuses a non-xc7a35t part.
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
        --write-flash|-f|--write-sram=0|*.mcs|*.bin)
            echo "error: refusing flash/non-SRAM argument $arg" >&2
            exit 1
            ;;
    esac
done

PART=xc7a35tftg256
echo "Programming FPGA SRAM (not flash)"
echo "  bit  : $BIT"
echo "  part : $PART"

DETECT=$(openFPGALoader --detect 2>&1 || true)
echo "$DETECT"
echo "$DETECT" | grep -qi 'xc7a35t\|7a35t' || {
    echo "error: JTAG device is not xc7a35t (got):" >&2
    echo "$DETECT" >&2
    exit 1
}

openFPGALoader -b alchitry_au --write-sram "$BIT"
echo "PROGRAM_OK  part=$PART  (SRAM, not flash)"
