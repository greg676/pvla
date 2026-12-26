#!/bin/sh
# PNG toolbar icons + tooltips + pvla-only trigger. No Parallel auto-add.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
OV="$ROOT/pulseview-overlay"
PATCH="$OV/patches/pulseview-0.4.2-pvla-gui.patch"
WRAP="$ROOT/pulseview-pvla"
APPLET="$ROOT/pvla-trigger/pvla-trigger-applet"

test -f "$OV/icons/add-decoder.png"
test -f "$OV/icons/pvla-trigger.png"
test -f "$OV/icons/channels.png"
test -f "$OV/icons/show-cursors.png"
for png in "$OV/icons"/*.png; do
	# PNG magic
	hdr=$(od -An -tx1 -N4 "$png" | tr -d ' \n')
	if [ "$hdr" != "89504e47" ]; then
		echo "FAIL: $png is not a PNG" >&2
		exit 1
	fi
done

grep -q 'icons/add-decoder.png' "$PATCH"
grep -q 'icons/pvla-trigger.png' "$PATCH"
grep -q 'icons/channels.png' "$PATCH"
grep -q 'icons/show-cursors.png' "$PATCH"
grep -q 'Add protocol decoder' "$PATCH"
grep -q 'Pattern / decoder trigger (PVLA)' "$PATCH"
if grep -q 'Sequential trigger' "$PATCH"; then
	echo "FAIL: sequential trigger tooltip was rejected" >&2
	exit 1
fi
grep -q 'Configure Channels' "$PATCH"
grep -q 'Show Cursors' "$PATCH"
grep -q 'driver()->name() == "pvla"' "$PATCH"
grep -q 'pvla_trigger_button_action_->setVisible(false)' "$PATCH"
grep -q 'QIcon(":/icons/add-decoder.png")' "$PATCH"
grep -q 'QIcon(":/icons/zoom-in.png")' "$PATCH"
# Must not keep fromTheme for the blank toolbar icons.
if grep -q 'fromTheme("zoom-in"' "$PATCH" && grep -A1 'fromTheme("zoom-in"' "$PATCH" | grep -q zoom-in.png; then
	# the minus side of the patch mentions fromTheme; plus side must not.
	:
fi
if grep '^+' "$PATCH" | grep -q 'fromTheme("zoom-in"'; then
	echo "FAIL: patched zoom-in still uses fromTheme" >&2
	exit 1
fi
if grep '^+' "$PATCH" | grep 'add-decoder' | grep -q '\.svg'; then
	echo "FAIL: add-decoder must use PNG on the + side" >&2
	exit 1
fi
grep -q 'pv/dialogs/pvlatrigger.cpp' "$PATCH"
grep -q 'pv/dialogs/pvlawidth.cpp' "$PATCH"
grep -q 'icons/pvla-width.png' "$PATCH"
test -f "$OV/pv/dialogs/pvlatrigger.cpp"
test -f "$OV/pv/dialogs/pvlawidth.cpp"
test -f "$OV/icons/pvla-width.png"
grep -q 'Native PulseView channel' "$OV/pv/dialogs/pvlatrigger.cpp"
grep -q 'hw_stages' "$OV/pv/dialogs/pvlatrigger.cpp"
grep -q 'fx2lafw' "$OV/pv/dialogs/pvlatrigger.cpp"
# Dialog must not duplicate Run / Run continuous / Stop.
if grep -E 'Run continuous|sr_session_start' "$OV/pv/dialogs/pvlatrigger.cpp"; then
	echo "FAIL: trigger popup must not duplicate Run continuous" >&2
	exit 1
fi
# No Parallel auto-add.
if grep -Eiq 'auto.*parallel|add_decoder.*parallel' "$OV/pv/dialogs/pvlatrigger.cpp" "$PATCH" "$WRAP"; then
	echo "FAIL: must not auto-add Parallel" >&2
	exit 1
fi
# No freeze-dump.
if grep -Eiq 'freeze.dump|filled&&pp_valid' "$OV/pv/dialogs/pvlatrigger.cpp" "$PATCH"; then
	echo "FAIL: no freeze-dump banks" >&2
	exit 1
fi
test -x "$APPLET"
grep -q 'PVLA_TRIGGER_APPLET' "$WRAP"
grep -q 'PREFIX/bin/pulseview' "$WRAP" || grep -q '\$PREFIX/bin/pulseview' "$WRAP"

# Optional: apply the 0.4.2 patch when a tarball is already on disk.
for tb in "${PULSEVIEW_TARBALL:-}" /tmp/pv-src/pulseview-0.4.2.tar.gz; do
	[ -n "$tb" ] && [ -f "$tb" ] || continue
	work=$(mktemp -d)
	tar -C "$work" -xzf "$tb"
	tree=$(find "$work" -maxdepth 1 -type d -name 'pulseview*' | head -1)
	cp -a "$OV/icons/." "$tree/icons/"
	cp -a "$OV/pv/dialogs/." "$tree/pv/dialogs/"
	( cd "$tree" && patch -p1 < "$PATCH" >/dev/null )
	grep -q 'Pattern / decoder trigger (PVLA)' "$tree/pv/toolbars/mainbar.cpp"
	grep -q 'QIcon(":/icons/add-decoder.png")' "$tree/pv/toolbars/mainbar.cpp"
	rm -rf "$work"
	break
done
echo "PASS toolbar PNG icons + pvla-only trigger wiring"
