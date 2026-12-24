#!/bin/sh
# Rebuild libsigrok 0.5.2 with the pvla driver. Keep PulseView 0.4.2.
# Runs from this unzip (vendor tarball). Does not flash. Does not rewrite NeoRV32.
set -eu

HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
PREFIX="${PVLA_SIGROK_PREFIX:-$HOME/.local/pvla-sigrok}"
BUILD="${PVLA_SIGROK_BUILD:-$HOME/.cache/pvla-libsigrok}"
VER=0.5.2
TARBALL="libsigrok-${VER}.tar.gz"
VENDOR="$HERE/vendor/$TARBALL"
URL="https://sigrok.org/download/source/libsigrok/${TARBALL}"
GH_URL="https://github.com/sigrokproject/libsigrok/archive/refs/tags/libsigrok-${VER}.tar.gz"

echo "prefix : $PREFIX"
echo "build  : $BUILD"
echo "here   : $HERE"
mkdir -p "$BUILD" "$PREFIX"

if [ -f "$VENDOR" ]; then
	echo "using packaged $VENDOR"
	cp -f "$VENDOR" "$BUILD/$TARBALL"
elif [ ! -f "$BUILD/$TARBALL" ]; then
	echo "vendor tarball missing; download $TARBALL"
	if ! wget -O "$BUILD/$TARBALL" "$URL"; then
		wget -O "$BUILD/$TARBALL" "$GH_URL"
	fi
fi

SRC="$BUILD/libsigrok-${VER}"
rm -rf "$SRC"
tar -C "$BUILD" -xf "$BUILD/$TARBALL"
# GitHub archive unpacks as libsigrok-libsigrok-0.5.2
if [ ! -d "$SRC" ]; then
	if [ -d "$BUILD/libsigrok-libsigrok-${VER}" ]; then
		mv "$BUILD/libsigrok-libsigrok-${VER}" "$SRC"
	else
		echo "error: unpacked tree not found" >&2
		exit 1
	fi
fi

mkdir -p "$SRC/src/hardware/pvla" "$SRC/src/hardware/sipeed-slogic-analyzer"
cp -a "$HERE/overlay/src/hardware/pvla/." "$SRC/src/hardware/pvla/"
cp -a "$HERE/overlay/src/hardware/sipeed-slogic-analyzer/." "$SRC/src/hardware/sipeed-slogic-analyzer/"
( cd "$SRC" && patch -p1 < "$HERE/patches/libsigrok-0.5.2-pvla.patch" )

cd "$SRC"
if [ ! -f configure ]; then
	./autogen.sh
fi
./configure --prefix="$PREFIX" --enable-pvla --enable-sipeed-slogic-analyzer
make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
make install

# PNG toolbar + PVLA trigger popup. Distro /usr/bin/pulseview stays if this fails.
if [ "${PVLA_SKIP_PULSEVIEW:-}" != "1" ]; then
	if ! sh "$HERE/install-pulseview.sh"; then
		echo "warn: PulseView 0.4.2 rebuild skipped (need Qt5/cmake/libsigrokcxx). Distro binary keeps blank SVG toolbar icons." >&2
	fi
fi

echo
echo "Installed libsigrok $VER + pvla + sipeed-slogic-analyzer to $PREFIX"
echo
echo "  export LD_LIBRARY_PATH=$PREFIX/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
echo "  $HERE/sigrok-cli-pvla --list-supported | grep pvla"
echo "  $HERE/sigrok-cli-pvla -d pvla --scan"
echo "  $HERE/sigrok-cli-pvla -L   # uart i2c spi parallel pvla_counter"
echo "  $HERE/pulseview-pvla   # PREFIX/bin/pulseview if rebuilt; else distro 0.4.2"
echo "  $HERE/pvla-trigger/pvla-trigger-applet --driver pvla   # undocked trigger (pvla only)"
echo
echo "PulseView Connect Step 1 (SIGROK_DRIVER_LIST, not --driver):"
echo "  fx2lafw                    # cheap 8-bit 24 MHz stock driver id"
echo "  sipeed-slogic-analyzer     # SLogic16U3 (overlaid; not 'slogic')"
echo "  pvla                       # PVLA Alchitry Au V2 Ft+"
echo "  device after Scan: PVLA Alchitry Au V2 Ft+ with 8 channels"
echo
echo "Packed counter as numbers (stock Add decoder popup, not last-session restore):"
echo "  pulseview-pvla passes -c (--clean); does not restore ~/.local/share/pulseview."
echo "  Add decoder → Parallel (or I2C / SPI / UART); D0–D7 auto-match; leave CLK unused."
echo "  Optional later: File → Restore session setup → $HERE/session/pvla-parallel.pvs"
echo
echo "udev (once):"
echo "  sudo cp $HERE/udev/60-libsigrok-pvla.rules /etc/udev/rules.d/"
echo "  sudo udevadm control --reload-rules && sudo udevadm trigger"
echo
echo "Do not apt-upgrade pulseview past 0.4.2. Do not flash QSPI."
