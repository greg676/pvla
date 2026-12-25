#!/usr/bin/env python3
"""GPL-side recipe → CFG words. Does not import MIT host modules."""
from __future__ import annotations

import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(ROOT, "pvla-trigger"))

from pvla_trigger_recipe import encode_stage_words, validate  # noqa: E402


def main() -> int:
    rec = validate({
        "trigger_line_pct": 40,
        "hw_enable": True,
        "hw_stages": [
            {"ch": ["r", "x", "x", "x", "x", "x", "x", "x"]},
            {"ch": "x1xxxxxx", "pulse_min": 3, "pulse_max": 8},
            {"ch": "xxfxxxxx"},
            {"ch": "xxxe xxxx".replace(" ", ""), "pulse_min": 2, "pulse_max": 0},
        ],
    })
    if len(rec["hw_stages"]) != 4:
        print("FAIL: expected 4 stages", file=sys.stderr)
        return 1
    w0 = encode_stage_words(rec["hw_stages"][0])
    if (w0[1] & 0x3) != 1:
        print(f"FAIL: stage0 rise {w0}", file=sys.stderr)
        return 1
    w1 = encode_stage_words(rec["hw_stages"][1])
    if (w1[0] & 0xFFFF) != 0x0002 or ((w1[0] >> 16) & 0xFFFF) != 0x0002:
        print(f"FAIL: stage1 level {w1}", file=sys.stderr)
        return 1
    if (w1[2] & 0xFFFF) != 3 or ((w1[2] >> 16) & 0xFFFF) != 8:
        print(f"FAIL: stage1 pulse {w1}", file=sys.stderr)
        return 1
    w2 = encode_stage_words(rec["hw_stages"][2])
    if ((w2[1] >> 4) & 0x3) != 2:
        print(f"FAIL: stage2 fall {w2}", file=sys.stderr)
        return 1
    try:
        validate({"hw_stages": [{}, {}, {}, {}, {}]})
    except ValueError:
        pass
    else:
        print("FAIL: 5 stages must be rejected", file=sys.stderr)
        return 1
    print("PASS recipe 1-4 hardware stages + pulse widths")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
