# Shared by pulseview-pvla / sigrok-cli-pvla.
# libsigrokdecode 0.5.2: SIGROKDECODE_DIR is one extra search path. Pointing
# it at overlay/decoders alone hides stock UART/I2C/SPI/Parallel.
# Build a combined dir: overlay first, then the system decoder tree.
#
# Requires: HERE (install tree). Optional: PVLA_SYS_DECODERS (test override).
# No-op if SIGROKDECODE_DIR is already set.
#
# Connect Step 1 driver ids (the parenthetical names), not USB chip names.
# PulseView --driver only auto-scans one device and still lists every driver.

pvla_export_driver_list() {
	if [ -n "${SIGROK_DRIVER_LIST:-}" ]; then
		return 0
	fi
	# 8-bit 24 MHz stock, SLogic16U3, PVLA. 0.5.2 has no slogic id.
	export SIGROK_DRIVER_LIST="${PVLA_DRIVER_LIST:-fx2lafw,sipeed-slogic-analyzer,pvla}"
}

pvla_export_decoder_dir() {
	overlay="${HERE}/overlay/decoders"
	sys="${PVLA_SYS_DECODERS:-}"

	if [ -z "$sys" ]; then
		for d in \
			/usr/share/libsigrokdecode/decoders \
			/usr/local/share/libsigrokdecode/decoders \
			"${PVLA_SIGROK_PREFIX:-$HOME/.local/pvla-sigrok}/share/libsigrokdecode/decoders"
		do
			if [ -d "$d/uart" ] && [ -d "$d/i2c" ] && [ -d "$d/spi" ] && [ -d "$d/parallel" ]; then
				sys=$d
				break
			fi
		done
	fi

	if [ -n "${SIGROKDECODE_DIR:-}" ]; then
		return 0
	fi
	if [ -z "$sys" ]; then
		if [ -d "$overlay" ]; then
			export SIGROKDECODE_DIR="$overlay"
		fi
		return 0
	fi
	if [ ! -d "$overlay" ]; then
		export SIGROKDECODE_DIR="$sys"
		return 0
	fi

	comb="${XDG_CACHE_HOME:-$HOME/.cache}/pvla-sigrok/decoders"
	mkdir -p "$comb"
	rm -rf "$comb"
	mkdir -p "$comb"
	for pd in "$sys"/*; do
		[ -d "$pd" ] || continue
		ln -s "$pd" "$comb/$(basename "$pd")"
	done
	for pd in "$overlay"/*; do
		[ -d "$pd" ] || continue
		ln -sfn "$pd" "$comb/$(basename "$pd")"
	done
	export SIGROKDECODE_DIR="$comb"
}
