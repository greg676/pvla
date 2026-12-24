#!/bin/sh
# One-shot pattern / decoder recipe: pvla-only, host match, no stages 0–7.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export PYTHONPATH="$ROOT/pvla-trigger${PYTHONPATH:+:$PYTHONPATH}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
export XDG_DATA_HOME="$tmp/share"
export PVLA_TRIGGER_RECIPE="$tmp/recipe.json"

python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --self-test --driver pvla
python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --print-recipe --driver pvla | grep -q '"driver": "pvla"'
python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --print-recipe --driver pvla | grep -q '"mode": "one-shot"'
python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --print-recipe --driver pvla | grep -q '"pattern_unit": false'
if python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --print-recipe --driver pvla | grep -q '"stages"'; then
	echo "FAIL: sequential stages must not be in the recipe" >&2
	exit 1
fi

if python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --self-test --driver fx2lafw; then
	echo "FAIL: fx2lafw must not get the trigger applet" >&2
	exit 1
fi
if python3 "$ROOT/pvla-trigger/pvla_trigger_applet.py" --self-test --driver sipeed-slogic-analyzer; then
	echo "FAIL: sipeed-slogic-analyzer must not get the trigger applet" >&2
	exit 1
fi

python3 - << PY
from pvla_trigger_recipe import default_recipe, validate, save, load, parse_u8, BLOCKED_DRIVERS
from pvla_trigger_match import find_match, lock_index

assert parse_u8("0x54") == 84
assert parse_u8("84") == 84
assert parse_u8("54") == 54
assert parse_u8("54h") == 0x54
rec = default_recipe()
assert rec["protocol"] == "pattern"
assert rec["mode"] == "one-shot"
assert rec["pattern"]["hex"] == "0x54"
assert rec["pattern"]["decimal"] == 84
assert rec["trigger_line_pct"] == 50
assert "stages" not in rec
assert rec["fpga"]["pattern_unit"] is False
assert rec["fpga"]["out_cmd"] is False
p = "$tmp/r.json"
save(rec, path=p, driver="pvla")
back = load(path=p, driver="pvla")
assert back["trigger_line_pct"] == 50
assert back["pattern"]["value"] == 0x54
# Old sequential v1 recipes are ignored, not replayed.
v1 = {"version": 1, "driver": "pvla", "stabilize_n": 4, "stages": [{"role": "lock"}]}
out = validate(v1, driver="pvla")
assert "stages" not in out
assert out["mode"] == "one-shot"
samples = list(range(256))
hit = find_match(back, samples=samples)
assert hit["matched"] and hit["match_sample"] == 0x54
assert lock_index(1000, 50) == 499
i2c = validate({"protocol": "i2c", "i2c": {"address": {"hex": "0x50"}, "data": {"decimal": 18}}})
assert i2c["i2c"]["address"]["value"] == 0x50
assert i2c["i2c"]["data"]["value"] == 18
and_hit = find_match(i2c, annotations=[
    {"pd": "i2c", "cls": "address", "value": 0x50, "ss": 3},
    {"pd": "i2c", "cls": "data", "value": 18, "ss": 9},
])
assert and_hit["matched"] and and_hit["match_sample"] == 9
and_miss = find_match(i2c, annotations=[
    {"pd": "i2c", "cls": "data", "value": 18, "ss": 9},
])
assert not and_miss["matched"]
for d in BLOCKED_DRIVERS:
    try:
        validate(rec, driver=d)
    except ValueError:
        continue
    raise SystemExit(f"FAIL: {d} must be refused")
print("PASS recipe model")
PY

if grep -E 'QTableWidget|stabilize_|lock_edge_|stages_' "$ROOT/pulseview-overlay/pv/dialogs/pvlatrigger.cpp"; then
	echo "FAIL: sequential stage UI must not remain in the popup" >&2
	exit 1
fi
echo "PASS pvla trigger applet (pvla-only, one-shot pattern/decoder)"
