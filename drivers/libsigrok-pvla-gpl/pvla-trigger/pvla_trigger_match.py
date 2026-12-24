#!/usr/bin/env python3
"""Host-side PVLA trigger match. No FPGA. No freeze-dump.

Packed PVLA samples are 1 byte/sample (D0–D7). Pattern is that byte.
Decoder-output match consumes stock PD annotations (I2C/SPI/UART/Parallel).
"""
from __future__ import annotations

from typing import Any, Iterable, Mapping, Sequence

from pvla_trigger_recipe import parse_u8, validate


def lock_index(n_samples: int, trigger_line_pct: int) -> int:
    if n_samples <= 0:
        return 0
    pct = max(0, min(100, int(trigger_line_pct)))
    idx = (n_samples - 1) * pct // 100
    return max(0, min(n_samples - 1, idx))


def match_pattern_bytes(samples: Sequence[int], value: int) -> int | None:
    want = parse_u8(value)
    for i, b in enumerate(samples):
        if int(b) & 0xFF == want:
            return i
    return None


def _ann_pd(ann: Mapping[str, Any]) -> str:
    return str(ann.get("pd") or ann.get("decoder") or "").lower()


def _ann_cls(ann: Mapping[str, Any]) -> str:
    return str(ann.get("cls") or ann.get("type") or ann.get("row") or "").lower()


def _ann_val(ann: Mapping[str, Any]) -> int | None:
    for key in ("value", "data", "byte"):
        if key in ann and ann[key] is not None:
            try:
                return parse_u8(ann[key])
            except ValueError:
                continue
    return None


def _ann_ss(ann: Mapping[str, Any]) -> int:
    return int(ann.get("ss") or ann.get("start") or 0)


def match_decoder_annotations(
    annotations: Iterable[Mapping[str, Any]], recipe: Mapping[str, Any]
) -> int | None:
    rec = validate(dict(recipe), driver="pvla")
    proto = rec["protocol"]
    anns = list(annotations)

    if proto == "pattern":
        return None

    if proto == "parallel":
        want = rec["parallel"]["value"]["value"]
        for a in anns:
            if _ann_pd(a) not in ("parallel", ""):
                continue
            if _ann_cls(a) in ("item", "data", "value", "parallel", ""):
                if _ann_val(a) == want:
                    return _ann_ss(a)
        return None

    if proto == "uart":
        want = rec["uart"]["data"]["value"]
        pin = rec["uart"]["pin"]
        for a in anns:
            if _ann_pd(a) not in ("uart", ""):
                continue
            cls = _ann_cls(a)
            if pin == "rx" and cls not in ("rx", "rx-data", "data", "uart", ""):
                continue
            if pin == "tx" and cls not in ("tx", "tx-data", "data", "uart", ""):
                continue
            if _ann_val(a) == want:
                return _ann_ss(a)
        return None

    if proto == "spi":
        want = rec["spi"]["data"]["value"]
        for a in anns:
            if _ann_pd(a) not in ("spi", ""):
                continue
            if _ann_val(a) == want:
                return _ann_ss(a)
        return None

    if proto == "i2c":
        addr = rec["i2c"]["address"]["value"]
        data = rec["i2c"]["data"]["value"]
        saw_addr = False
        for a in anns:
            if _ann_pd(a) not in ("i2c", ""):
                continue
            cls = _ann_cls(a)
            val = _ann_val(a)
            if val is None:
                continue
            if cls in ("address", "addr") and val == addr:
                saw_addr = True
                continue
            if saw_addr and cls in ("data", "data-read", "data-write") and val == data:
                return _ann_ss(a)
        return None

    return None


def find_match(
    recipe: Mapping[str, Any],
    samples: Sequence[int] | None = None,
    annotations: Iterable[Mapping[str, Any]] | None = None,
) -> dict[str, Any]:
    rec = validate(dict(recipe), driver="pvla")
    proto = rec["protocol"]
    sample_i = None
    if proto in ("pattern", "parallel") and samples is not None:
        want = rec["pattern"]["value"] if proto == "pattern" else rec["parallel"]["value"]["value"]
        sample_i = match_pattern_bytes(samples, want)
    ann_i = None
    if annotations is not None and proto != "pattern":
        ann_i = match_decoder_annotations(annotations, rec)
    hit = sample_i if sample_i is not None else ann_i
    n = len(samples) if samples is not None else 0
    return {
        "matched": hit is not None,
        "match_sample": hit,
        "lock_index": lock_index(n, rec["trigger_line_pct"]) if n else None,
        "protocol": proto,
        "mode": "one-shot",
        "fpga": False,
    }
