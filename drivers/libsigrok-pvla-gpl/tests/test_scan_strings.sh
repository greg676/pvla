#!/bin/sh
# Fail closed if PulseView Scan labels drift.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
API="$ROOT/overlay/src/hardware/pvla/api.c"
PROTO_C="$ROOT/overlay/src/hardware/pvla/protocol.c"
PROTO_H="$ROOT/overlay/src/hardware/pvla/protocol.h"

grep -q '.name = "pvla"' "$API"
grep -q '.longname = "PVLA Alchitry Au V2 Ft+"' "$API"
grep -q '#define PVLA_VENDOR			"PVLA"' "$PROTO_H"
grep -q '#define PVLA_MODEL			"Alchitry Au V2 Ft+"' "$PROTO_H"
grep -q '0x601f' "$PROTO_H"
grep -q '0x0403' "$PROTO_H"
# Must not claim the Au/Pt FT2232 JTAG bridge.
if grep -q '0x6010' "$PROTO_H"; then
	echo "FAIL: driver matches 0403:6010 (FT2232 JTAG)" >&2
	exit 1
fi
grep -q '"D0"' "$API"
grep -q 'SR_CONF_LOGIC_ANALYZER' "$API"
grep -q 'SR_CONF_TRIGGER_MATCH' "$API"
grep -q 'SR_CONF_CAPTURE_RATIO' "$API"
grep -q 'SR_TRIGGER_EDGE' "$API"
grep -q '4096' "$PROTO_H"
# FT_OPEN_BY_INDEX is 0x10; 1 is OPEN_BY_SERIAL_NUMBER.
grep -q '0x00000010' "$PROTO_C"
if grep -E -q 'PVLA_FT_OPEN_BY_INDEX[[:space:]]+1([^0-9x]|$)' "$PROTO_C"; then
	echo "FAIL: PVLA_FT_OPEN_BY_INDEX must be 0x00000010, not 1" >&2
	exit 1
fi
if grep -q 'PVLA_D3XX_CHUNK_MIN' "$PROTO_H"; then
	echo "FAIL: D3XX stream must be 4 KiB FPGA burst, not 256 KiB clamp" >&2
	exit 1
fi
grep -q 'FT_SetTransferParams' "$PROTO_C"
grep -q 'FT_WritePipeEx' "$PROTO_C"
grep -q 'PVLA_CMD_CFG' "$ROOT/overlay/src/hardware/pvla/pvla_wire.h"
grep -q 'pvla_pack_cfg' "$PROTO_C"
grep -q 'PVLA_CMD_ABORT' "$PROTO_C"
grep -q 'SR_DF_TRIGGER' "$PROTO_C"
grep -q 'typedef unsigned int pvla_ft_bool' "$PROTO_C"
if grep -q 'uint8_t fNonThreadSafeTransfer' "$PROTO_C"; then
	echo "FAIL: BOOL must be unsigned int (Types.h), not uint8_t" >&2
	exit 1
fi
# Failed ReadPipeAsync must not AbortPipe (D3XX libusb SIGABRT).
if grep -A6 'FT_ReadPipeAsync start failed' "$PROTO_C" | grep -q 'pvla_abort_acquisition'; then
	echo "FAIL: D3XX start fail must not call pvla_abort_acquisition" >&2
	exit 1
fi
# Jetson linux-arm-v8 FT_IO_PENDING is 24, INCOMPLETE is 25.
grep -q '#define PVLA_FT_IO_PENDING	24' "$PROTO_C"
grep -q '#define PVLA_FT_IO_INCOMPLETE	25' "$PROTO_C"
if grep -E -q '#define PVLA_FT_IO_PENDING	32([^0-9]|$)'; then
	echo "FAIL: PVLA_FT_IO_PENDING must be 24 on Jetson D3XX" >&2
	exit 1
fi
if awk '/^static int capture_poll\(/,/^SR_PRIV void pvla_abort_acquisition/' "$PROTO_C" | grep -q 'pvla_acquisition_stop'; then
	echo "FAIL: capture_poll must not call pvla_acquisition_stop" >&2
	exit 1
fi
if awk '/^static int capture_poll\(/,/^SR_PRIV void pvla_abort_acquisition/' "$PROTO_C" | grep -q 'd3xx_finish'; then
	echo "FAIL: capture_poll must not FT_Close" >&2
	exit 1
fi
if grep -q 'g_idle_add' "$PROTO_C"; then
	echo "FAIL: g_idle_add is too late for sigrok-cli libusb_exit" >&2
	exit 1
fi
grep -q 'd3xx_finish' "$PROTO_C"
if ! awk '/^SR_PRIV int pvla_acquisition_start\(/,/^SR_PRIV int pvla_acquisition_stop/' "$PROTO_C" | grep -q 'd3xx_open'; then
	echo "FAIL: acquisition_start must re-open D3XX after Stop" >&2
	exit 1
fi
if ! awk '/^SR_PRIV int pvla_acquisition_stop\(/,/^}/' "$PROTO_C" | grep -q 'd3xx_finish'; then
	echo "FAIL: acquisition_stop must d3xx_finish so Scan/Run works again" >&2
	exit 1
fi
if awk '/^SR_PRIV void pvla_abort_acquisition\(/,/^}/' "$PROTO_C" | grep -q 'AbortPipe('; then
	echo "FAIL: abort_acquisition must not AbortPipe" >&2
	exit 1
fi
if awk '/^static int capture_poll\(/,/^SR_PRIV void pvla_abort_acquisition/' "$PROTO_C" | grep -q 'AbortPipe'; then
	echo "FAIL: capture_poll must not AbortPipe" >&2
	exit 1
fi
if ! awk '/^static void d3xx_release\(/,/^static void d3xx_finish/' "$PROTO_C" | grep -q 'AbortPipe'; then
	echo "FAIL: d3xx_release must AbortPipe leftover URBs after drain" >&2
	exit 1
fi
PVS="$ROOT/session/pvla-parallel.pvs"
PD="$ROOT/overlay/decoders/pvla_counter/pd.py"
grep -q 'decoder0\\id=parallel' "$PVS"
grep -q 'decoder1\\id=pvla_counter' "$PVS"
if grep -qi uart "$PVS"; then
	echo "FAIL: Parallel session must not use UART" >&2
	exit 1
fi
for i in 0 1 2 3 4 5 6 7; do
	grep -q "assigned_signal_name=D$i" "$PVS"
done
# CLK must stay unassigned so Parallel samples on any D0–D7 edge.
if grep '^channel0\\' "$PVS" | grep -q assigned_signal_name; then
	echo "FAIL: Parallel CLK must be unused" >&2
	exit 1
fi
grep -q "id = 'pvla_counter'" "$PD"
grep -q "inputs = \\['parallel'\\]" "$PD"
grep -q '%u (0x%02x)' "$PD"
# Sipeed SLogic16U3 overlay (GPL-3) compiled into the 0.5.2 rebuild.
SLOGIC="$ROOT/overlay/src/hardware/sipeed-slogic-analyzer"
PATCH="$ROOT/patches/libsigrok-0.5.2-pvla.patch"
grep -q '.name = "sipeed-slogic-analyzer"' "$SLOGIC/api.c"
grep -q '.longname = "Sipeed SLogic Analyzer"' "$SLOGIC/api.c"
grep -q 'SLOGIC_PID_16U3' "$SLOGIC/slogic/slogic.h"
grep -q '0x3031' "$SLOGIC/slogic/slogic.h"
grep -q '0x359f' "$SLOGIC/slogic/slogic.h"
grep -q 'sr_channel_group_new' "$SLOGIC/compat-0.5.2.h"
grep -q 'std_i32_idx' "$SLOGIC/compat-0.5.2.h"
grep -q 'std_session_send_df_trigger' "$SLOGIC/compat-0.5.2.h"
# 0.5.2 proto.h already exports these; static inlines redefinition-fail on Jetson.
if grep -E 'static[[:space:]]+inline[[:space:]].*sr_dev_inst_user_new' "$SLOGIC/compat-0.5.2.h"; then
	echo "FAIL: do not shim sr_dev_inst_user_new (already in proto.h)" >&2
	exit 1
fi
if grep -E 'static[[:space:]]+inline[[:space:]].*sr_session_trigger_get' "$SLOGIC/compat-0.5.2.h"; then
	echo "FAIL: do not shim sr_session_trigger_get (already in proto.h)" >&2
	exit 1
fi
grep -q 'HW_SIPEED_SLOGIC_ANALYZER' "$PATCH"
grep -q 'pthread_create' "$PATCH"
grep -q 'sipeed-slogic-analyzer' "$PATCH"
grep -q 'idProduct}=="3031"' "$ROOT/udev/60-libsigrok-pvla.rules"
grep -q 'idVendor}=="359f"' "$ROOT/udev/60-libsigrok-pvla.rules"
grep -q -- '--enable-sipeed-slogic-analyzer' "$ROOT/install-jetson.sh"
grep -q 'src/hardware/sipeed-slogic-analyzer' "$ROOT/install-jetson.sh"
if grep -q 'saleae-logic16' "$SLOGIC/api.c"; then
	echo "FAIL: 16-ch is SLogic16U3, not saleae-logic16" >&2
	exit 1
fi
echo "PASS scan strings: PVLA Alchitry Au V2 Ft+ (pvla) + SLogic16U3 (sipeed-slogic-analyzer)"
