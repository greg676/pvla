#!/bin/sh
# Rebuild PulseView 0.4.2 with PNG toolbar icons + PVLA trigger popup.
# Called from install-jetson.sh. Does not flash. Does not rewrite NeoRV32.
# If cmake/Qt deps are missing, warn and keep the distro /usr/bin/pulseview.
set -eu

HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
PREFIX="${PVLA_SIGROK_PREFIX:-$HOME/.local/pvla-sigrok}"
BUILD="${PVLA_SIGROK_BUILD:-$HOME/.cache/pvla-libsigrok}"
PV_VER=0.4.2
TARBALL="pulseview-${PV_VER}.tar.gz"
URL="https://sigrok.org/download/source/pulseview/${TARBALL}"
GH_URL="https://github.com/sigrokproject/pulseview/archive/refs/tags/pulseview-${PV_VER}.tar.gz"
EXPECT_SHA="${PULSEVIEW_TARBALL_SHA256:-f042f77a3e1b35bf30666330e36ec38fab8d248c3693c37b7e35d401c3bfabcb}"
OVERLAY="$HERE/pulseview-overlay"

if [ ! -d "$OVERLAY/icons" ] || [ ! -f "$OVERLAY/patches/pulseview-${PV_VER}-pvla-gui.patch" ]; then
	echo "pulseview overlay missing under $OVERLAY" >&2
	exit 1
fi

mkdir -p "$BUILD"
if [ ! -f "$BUILD/$TARBALL" ]; then
	echo "download $TARBALL"
	if ! wget -O "$BUILD/$TARBALL" "$URL"; then
		wget -O "$BUILD/$TARBALL" "$GH_URL"
	fi
fi
if command -v sha256sum >/dev/null 2>&1; then
	got=$(sha256sum "$BUILD/$TARBALL" | awk '{print $1}')
	if [ "$got" != "$EXPECT_SHA" ]; then
		echo "warn: $TARBALL sha256 $got (expected $EXPECT_SHA)" >&2
	fi
fi

SRC="$BUILD/pulseview-${PV_VER}"
rm -rf "$SRC"
tar -C "$BUILD" -xf "$BUILD/$TARBALL"
if [ ! -d "$SRC" ]; then
	if [ -d "$BUILD/pulseview-pulseview-${PV_VER}" ]; then
		mv "$BUILD/pulseview-pulseview-${PV_VER}" "$SRC"
	else
		echo "error: pulseview tree not found" >&2
		exit 1
	fi
fi

cp -a "$OVERLAY/icons/." "$SRC/icons/"
cp -a "$OVERLAY/pv/dialogs/pvlatrigger.cpp" "$SRC/pv/dialogs/"
cp -a "$OVERLAY/pv/dialogs/pvlatrigger.hpp" "$SRC/pv/dialogs/"
# Ubuntu 24.04 / gcc 13 / glib 2.80: stock 0.4.2 tarball does not build without these.
( cd "$SRC" && patch -p1 < "$OVERLAY/patches/pulseview-${PV_VER}-c-linkage.patch" )
( cd "$SRC" && patch -p1 < "$OVERLAY/patches/pulseview-${PV_VER}-qt5-forcesign.patch" )
( cd "$SRC" && patch -p1 < "$OVERLAY/patches/pulseview-${PV_VER}-pvla-gui.patch" )

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export LD_LIBRARY_PATH="$PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
BDIR="$BUILD/pulseview-${PV_VER}-build"
rm -rf "$BDIR"
mkdir -p "$BDIR"
cd "$BDIR"
cmake "$SRC" \
	-DCMAKE_INSTALL_PREFIX="$PREFIX" \
	-DCMAKE_PREFIX_PATH="$PREFIX" \
	-DDISABLE_WERROR=TRUE \
	-DENABLE_DECODE=TRUE
make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
make install
echo "Installed PulseView $PV_VER (PNG toolbar + PVLA trigger) to $PREFIX/bin/pulseview"
