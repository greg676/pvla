#!/usr/bin/env python3
"""PVLA one-shot pattern / decoder / hardware-trigger recipe.

Native PulseView channel triggers (0/1/r/f/e) map in the libsigrok driver.
This recipe adds 1–4 sequential FPGA stages with pulse-width min/max.
fx2lafw and sipeed-slogic-analyzer must not use this applet.
"""
from __future__ import annotations

import json
import os
import re
from typing import Any

DRIVER_PVLA = "pvla"
BLOCKED_DRIVERS = ("fx2lafw", "sipeed-slogic-analyzer")
PROTOCOLS = ("pattern", "i2c", "spi", "uart", "parallel")
UART_PINS = ("rx", "tx")
RECIPE_VERSION = 3
CH_TOKENS = ("x", "0", "1", "r", "f", "e")
LEVEL_X, LEVEL_LOW, LEVEL_HIGH = 2, 0, 1
EDGE_NONE, EDGE_RISE, EDGE_FALL, EDGE_BOTH = 0, 1, 2, 3


def parse_u8(text: Any) -> int:
    """8-bit value. Hex (0x54, 54h, $54) or decimal (84). Both are first-class."""
    if isinstance(text, bool):
        raise ValueError("8-bit value invalid")
    if isinstance(text, int):
        n = text
    else:
        s = str(text).strip().lower().replace("_", "")
        if not s:
            raise ValueError("empty 8-bit value")
        if s.startswith(("0x", "0X", "$")):
            n = int(s.replace("$", "0x"), 16)
        elif s.endswith("h") and re.match(r"^[0-9a-f]+h$", s):
            n = int(s[:-1], 16)
        else:
            n = int(s, 10)
    if n < 0 or n > 255:
        raise ValueError("8-bit value must be 0–255")
    return n


def u8_fields(n: int) -> dict[str, Any]:
    n = parse_u8(n)
    return {"value": n, "hex": f"0x{n:02X}", "decimal": n}


def default_ch() -> list[str]:
    return ["x"] * 8


def default_stage() -> dict[str, Any]:
    return {"ch": default_ch(), "pulse_min": 0, "pulse_max": 0}


def default_recipe() -> dict[str, Any]:
    return {
        "version": RECIPE_VERSION,
        "driver": DRIVER_PVLA,
        "mode": "one-shot",
        "protocol": "pattern",
        "trigger_line_pct": 50,
        "pattern": u8_fields(0x54),
        "hw_enable": True,
        "hw_stages": [default_stage()],
        "i2c": {"address": u8_fields(0x50), "data": u8_fields(0x54)},
        "spi": {"data": u8_fields(0x54)},
        "uart": {"data": u8_fields(0x54), "pin": "rx"},
        "parallel": {"value": u8_fields(0x54)},
        "fpga": {
            "pattern_unit": True,
            "out_cmd": True,
            "headers": False,
            "note": "CFG 0x03 + ARM 0x01. Native PulseView triggers also map to FPGA stages.",
        },
    }


def recipe_path(home: str | None = None) -> str:
    base = home if home is not None else os.environ.get("HOME", ".")
    xdg = os.environ.get("XDG_DATA_HOME", os.path.join(base, ".local", "share"))
    return os.path.join(xdg, "pulseview", "pvla-trigger-recipe.json")


def _u8_obj(src: Any, fallback: int) -> dict[str, Any]:
    if isinstance(src, dict):
        if "value" in src:
            return u8_fields(src["value"])
        if "hex" in src:
            return u8_fields(src["hex"])
        if "decimal" in src:
            return u8_fields(src["decimal"])
    if src is None:
        return u8_fields(fallback)
    return u8_fields(src)


def parse_ch_token(tok: Any) -> str:
    s = str(tok).strip().lower()
    if s in ("-", "dontcare", "don't-care", "x"):
        return "x"
    if s in ("0", "low", "zero"):
        return "0"
    if s in ("1", "high", "one"):
        return "1"
    if s in ("r", "rise", "rising"):
        return "r"
    if s in ("f", "fall", "falling"):
        return "f"
    if s in ("e", "b", "both", "edge"):
        return "e"
    raise ValueError(f"channel trigger must be one of {CH_TOKENS}")


def parse_ch_list(src: Any) -> list[str]:
    out = default_ch()
    if src is None:
        return out
    if isinstance(src, str):
        chars = [c for c in src.lower() if c not in ", \t"]
        for i, c in enumerate(chars[:8]):
            out[i] = parse_ch_token(c)
        return out
    if isinstance(src, (list, tuple)):
        for i, tok in enumerate(list(src)[:8]):
            out[i] = parse_ch_token(tok)
        return out
    raise ValueError("stage ch must be a string or list")


def encode_stage_words(stage: dict[str, Any]) -> tuple[int, int, int]:
    ch = parse_ch_list(stage.get("ch"))
    val = 0
    care = 0
    edge = 0
    for i, tok in enumerate(ch):
        if tok == "0":
            care |= 1 << i
        elif tok == "1":
            care |= 1 << i
            val |= 1 << i
        elif tok == "r":
            edge |= EDGE_RISE << (i * 2)
        elif tok == "f":
            edge |= EDGE_FALL << (i * 2)
        elif tok == "e":
            edge |= EDGE_BOTH << (i * 2)
    pmin = int(stage.get("pulse_min") or 0) & 0xFFFF
    pmax = int(stage.get("pulse_max") or 0) & 0xFFFF
    return (val | (care << 16), edge, pmin | (pmax << 16))


def validate_stage(src: Any) -> dict[str, Any]:
    st = default_stage()
    if not isinstance(src, dict):
        if src is not None:
            st["ch"] = parse_ch_list(src)
        return st
    if "ch" in src:
        st["ch"] = parse_ch_list(src["ch"])
    elif "levels" in src or "edges" in src:
        levels = list(src.get("levels") or [LEVEL_X] * 8)
        edges = list(src.get("edges") or [EDGE_NONE] * 8)
        ch = default_ch()
        for i in range(8):
            ek = int(edges[i]) if i < len(edges) else 0
            lv = int(levels[i]) if i < len(levels) else LEVEL_X
            if ek == EDGE_RISE:
                ch[i] = "r"
            elif ek == EDGE_FALL:
                ch[i] = "f"
            elif ek == EDGE_BOTH:
                ch[i] = "e"
            elif lv == LEVEL_LOW:
                ch[i] = "0"
            elif lv == LEVEL_HIGH:
                ch[i] = "1"
        st["ch"] = ch
    pmin = int(src.get("pulse_min") or 0)
    pmax = int(src.get("pulse_max") or 0)
    if pmin < 0 or pmin > 65535 or pmax < 0 or pmax > 65535:
        raise ValueError("pulse_min/max must be 0–65535 sample clocks")
    st["pulse_min"] = pmin
    st["pulse_max"] = pmax
    return st


def validate(recipe: dict[str, Any], driver: str = DRIVER_PVLA) -> dict[str, Any]:
    if driver in BLOCKED_DRIVERS:
        raise ValueError(
            f"{driver} keeps the stock USB backend; PVLA trigger applet is pvla-only"
        )
    if driver != DRIVER_PVLA:
        raise ValueError(f"pattern/decoder trigger applet is pvla-only, not {driver!r}")
    out = default_recipe()
    if not isinstance(recipe, dict):
        return out
    if recipe.get("driver") not in (None, DRIVER_PVLA):
        raise ValueError("recipe driver must be pvla")
    proto = str(recipe.get("protocol", "pattern"))
    if proto not in PROTOCOLS:
        raise ValueError(f"protocol must be one of {PROTOCOLS}")
    pct = int(recipe.get("trigger_line_pct", recipe.get("capture_ratio", 50)))
    if pct < 0 or pct > 100:
        raise ValueError("trigger_line_pct must be 0–100")
    out["protocol"] = proto
    out["trigger_line_pct"] = pct
    out["mode"] = "one-shot"
    out["pattern"] = _u8_obj(recipe.get("pattern"), 0x54)
    i2c = recipe.get("i2c") or {}
    if not isinstance(i2c, dict):
        i2c = {}
    out["i2c"] = {
        "address": _u8_obj(i2c.get("address"), 0x50),
        "data": _u8_obj(i2c.get("data"), 0x54),
    }
    spi = recipe.get("spi") or {}
    if not isinstance(spi, dict):
        spi = {}
    out["spi"] = {"data": _u8_obj(spi.get("data"), 0x54)}
    uart = recipe.get("uart") or {}
    if not isinstance(uart, dict):
        uart = {}
    pin = str(uart.get("pin", "rx")).lower()
    if pin not in UART_PINS:
        pin = "rx"
    out["uart"] = {"data": _u8_obj(uart.get("data"), 0x54), "pin": pin}
    par = recipe.get("parallel") or {}
    if not isinstance(par, dict):
        par = {}
    out["parallel"] = {"value": _u8_obj(par.get("value", recipe.get("pattern")), 0x54)}

    hw_enable = recipe.get("hw_enable", True)
    if isinstance(hw_enable, str):
        hw_enable = hw_enable.lower() not in ("0", "false", "no")
    out["hw_enable"] = bool(hw_enable)
    raw_stages = recipe.get("hw_stages")
    if raw_stages is None and recipe.get("stages") and isinstance(recipe.get("stages"), list):
        # Ignore legacy sequential v1 lock/stabilize recipes.
        raw_stages = None
    stages: list[dict[str, Any]] = []
    if isinstance(raw_stages, list) and raw_stages:
        if len(raw_stages) > 4:
            raise ValueError("hardware trigger supports 1–4 sequential stages")
        stages = [validate_stage(s) for s in raw_stages]
    if not stages:
        # Pattern recipe: one FPGA level stage from the 8-bit packed byte.
        ch = default_ch()
        pat = out["pattern"]["value"]
        for i in range(8):
            ch[i] = "1" if (pat >> i) & 1 else "0"
        stages = [{"ch": ch, "pulse_min": 0, "pulse_max": 0}]
    out["hw_stages"] = stages
    out["fpga"] = default_recipe()["fpga"]
    out["version"] = RECIPE_VERSION
    return out


def load(path: str | None = None, driver: str = DRIVER_PVLA) -> dict[str, Any]:
    p = path or recipe_path()
    if not os.path.isfile(p):
        return validate(default_recipe(), driver=driver)
    with open(p, encoding="utf-8") as f:
        data = json.load(f)
    return validate(data, driver=driver)


def save(recipe: dict[str, Any], path: str | None = None, driver: str = DRIVER_PVLA) -> str:
    out = validate(recipe, driver=driver)
    p = path or recipe_path()
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = p + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    os.replace(tmp, p)
    return p
