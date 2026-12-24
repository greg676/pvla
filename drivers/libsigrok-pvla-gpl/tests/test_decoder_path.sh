#!/bin/sh
# Combined SIGROKDECODE_DIR must keep UART/I2C/SPI/Parallel and prepend overlay.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WRAP="$ROOT/pulseview-pvla"
HELPER="$ROOT/pvla-decoder-path.sh"

if grep -q 'export SIGROKDECODE_DIR="$HERE/overlay/decoders"' "$WRAP"; then
	echo "FAIL: SIGROKDECODE_DIR must not be overlay/decoders alone" >&2
	exit 1
fi
if ! grep -q 'exec "\$PV_BIN" -c "\$@"' "$WRAP"; then
	echo "FAIL: pulseview-pvla must exec \$PV_BIN -c (no last-session restore, no -s)" >&2
	exit 1
fi
if ! grep -q 'PREFIX/bin/pulseview' "$WRAP"; then
	echo "FAIL: wrapper must prefer rebuilt PulseView in PREFIX" >&2
	exit 1
fi
grep -q 'PVLA_TRIGGER_APPLET' "$WRAP"
if grep -E '(^|[[:space:]])-s[[:space:]]|pvla-parallel\.pvs' "$WRAP" | grep -v '^#'; then
	echo "FAIL: pulseview-pvla must not pass -s or auto-apply a .pvs" >&2
	exit 1
fi
grep -q 'pvla-decoder-path.sh' "$WRAP"
grep -q 'pvla_export_driver_list' "$WRAP"
grep -q 'SIGROK_DRIVER_LIST' "$ROOT/patches/libsigrok-0.5.2-pvla.patch"
grep -q 'fx2lafw,sipeed-slogic-analyzer,pvla' "$HELPER"
if grep -q 'saleae-logic16' "$HELPER" "$WRAP"; then
	echo "FAIL: 16-ch is SLogic16U3 (sipeed-slogic-analyzer), not saleae-logic16" >&2
	exit 1
fi
if grep -q -- '--driver' "$WRAP"; then
	echo "FAIL: PulseView --driver does not shrink Connect; use SIGROK_DRIVER_LIST" >&2
	exit 1
fi
grep -q '/usr/share/libsigrokdecode/decoders' "$HELPER"
grep -q 'uart' "$HELPER"
grep -q 'i2c' "$HELPER"
grep -q 'spi' "$HELPER"
grep -q 'parallel' "$HELPER"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/sys/uart" "$tmp/sys/i2c" "$tmp/sys/spi" "$tmp/sys/parallel" \
	"$tmp/overlay/decoders/pvla_counter"
HERE=$tmp
export HERE
export PVLA_SYS_DECODERS="$tmp/sys"
export XDG_CACHE_HOME="$tmp/cache"
unset SIGROKDECODE_DIR
# shellcheck source=../pvla-decoder-path.sh
. "$HELPER"
pvla_export_decoder_dir
test -n "${SIGROKDECODE_DIR:-}"
test -L "$SIGROKDECODE_DIR/uart"
test -L "$SIGROKDECODE_DIR/i2c"
test -L "$SIGROKDECODE_DIR/spi"
test -L "$SIGROKDECODE_DIR/parallel"
test -L "$SIGROKDECODE_DIR/pvla_counter"
unset SIGROK_DRIVER_LIST
unset PVLA_DRIVER_LIST
pvla_export_driver_list
test "$SIGROK_DRIVER_LIST" = "fx2lafw,sipeed-slogic-analyzer,pvla"
echo "PASS decoder path + Connect driver ids fx2lafw,sipeed-slogic-analyzer,pvla"
