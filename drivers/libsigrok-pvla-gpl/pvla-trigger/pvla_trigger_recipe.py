#!/usr/bin/env python3
"""PVLA one-shot pattern / decoder-output trigger recipe.

Rejected: sequential stages 0–7, lock-edge, stabilize-N, Run continuous.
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
RECIPE_VERSION = 2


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


def default_recipe() -> dict[str, Any]:
    return {
        "version": RECIPE_VERSION,
        "driver": DRIVER_PVLA,
        "mode": "one-shot",
        "protocol": "pattern",
        "trigger_line_pct": 50,
        "pattern": u8_fields(0x54),
        "i2c": {"address": u8_fields(0x50), "data": u8_fields(0x54)},
        "spi": {"data": u8_fields(0x54)},
        "uart": {"data": u8_fields(0x54), "pin": "rx"},
        "parallel": {"value": u8_fields(0x54)},
        "fpga": {
            "pattern_unit": False,
            "out_cmd": False,
            "headers": False,
            "note": "Host-side match. FPGA pattern RTL not in SRAM 7c6dceb.",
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
    out["fpga"] = default_recipe()["fpga"]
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
