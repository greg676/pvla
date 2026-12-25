#!/usr/bin/env python3
"""Standalone PVLA pattern / decoder / hardware trigger applet (no PulseView).

One-shot recipe editor. Protocol picker, 8-bit hex+decimal, I2C addr AND data,
trigger-line percent, and 1–4 sequential FPGA stages with pulse-width min/max.
"""
from __future__ import annotations

import argparse
import os
import sys

from pvla_trigger_recipe import (
    BLOCKED_DRIVERS,
    DRIVER_PVLA,
    default_recipe,
    load,
    parse_ch_token,
    parse_u8,
    recipe_path,
    save,
    u8_fields,
    validate,
)
from pvla_trigger_match import find_match


def _tk_main(driver: str, path: str) -> int:
    import tkinter as tk
    from tkinter import ttk, messagebox

    rec = load(path, driver=driver)

    root = tk.Tk()
    root.title("PVLA pattern / decoder trigger")
    root.attributes("-topmost", True)

    proto = tk.StringVar(value=rec["protocol"])
    hex_s = tk.StringVar(value=rec["pattern"]["hex"])
    dec_s = tk.StringVar(value=str(rec["pattern"]["decimal"]))
    i2c_addr_hex = tk.StringVar(value=rec["i2c"]["address"]["hex"])
    i2c_addr_dec = tk.StringVar(value=str(rec["i2c"]["address"]["decimal"]))
    i2c_data_hex = tk.StringVar(value=rec["i2c"]["data"]["hex"])
    i2c_data_dec = tk.StringVar(value=str(rec["i2c"]["data"]["decimal"]))
    spi_hex = tk.StringVar(value=rec["spi"]["data"]["hex"])
    spi_dec = tk.StringVar(value=str(rec["spi"]["data"]["decimal"]))
    uart_hex = tk.StringVar(value=rec["uart"]["data"]["hex"])
    uart_dec = tk.StringVar(value=str(rec["uart"]["data"]["decimal"]))
    uart_pin = tk.StringVar(value=rec["uart"]["pin"])
    par_hex = tk.StringVar(value=rec["parallel"]["value"]["hex"])
    par_dec = tk.StringVar(value=str(rec["parallel"]["value"]["decimal"]))
    line = tk.IntVar(value=rec["trigger_line_pct"])
    hw_enable = tk.BooleanVar(value=bool(rec.get("hw_enable", True)))
    n_stages = tk.IntVar(value=max(1, min(4, len(rec.get("hw_stages") or [1]))))
    stage_ch = []
    stage_pmin = []
    stage_pmax = []
    for i in range(4):
        src = (rec.get("hw_stages") or [{}])[i] if i < len(rec.get("hw_stages") or []) else {}
        chs = list(src.get("ch") or ["x"] * 8)
        stage_ch.append([tk.StringVar(value=chs[j] if j < len(chs) else "x") for j in range(8)])
        stage_pmin.append(tk.StringVar(value=str(int(src.get("pulse_min") or 0))))
        stage_pmax.append(tk.StringVar(value=str(int(src.get("pulse_max") or 0))))
    syncing = {"on": False}

    def pair_set(hex_var: tk.StringVar, dec_var: tk.StringVar, n: int) -> None:
        f = u8_fields(n)
        hex_var.set(f["hex"])
        dec_var.set(str(f["decimal"]))

    def bind_pair(hex_var: tk.StringVar, dec_var: tk.StringVar) -> None:
        def from_hex(*_a: object) -> None:
            if syncing["on"]:
                return
            try:
                n = parse_u8(hex_var.get())
            except ValueError:
                return
            syncing["on"] = True
            pair_set(hex_var, dec_var, n)
            syncing["on"] = False

        def from_dec(*_a: object) -> None:
            if syncing["on"]:
                return
            try:
                n = parse_u8(dec_var.get())
            except ValueError:
                return
            syncing["on"] = True
            pair_set(hex_var, dec_var, n)
            syncing["on"] = False

        hex_var.trace_add("write", from_hex)
        dec_var.trace_add("write", from_dec)

    for h, d in (
        (hex_s, dec_s),
        (i2c_addr_hex, i2c_addr_dec),
        (i2c_data_hex, i2c_data_dec),
        (spi_hex, spi_dec),
        (uart_hex, uart_dec),
        (par_hex, par_dec),
    ):
        bind_pair(h, d)

    ttk.Label(root, text="One-shot Run. Native PulseView triggers or 1–4 FPGA stages.").grid(
        row=0, column=0, columnspan=4, sticky="w", padx=8, pady=(8, 4)
    )
    ttk.Label(root, text="Protocol").grid(row=1, column=0, sticky="w", padx=8)
    proto_box = ttk.Combobox(
        root,
        textvariable=proto,
        values=("pattern", "i2c", "spi", "uart", "parallel"),
        state="readonly",
        width=12,
    )
    proto_box.grid(row=1, column=1, sticky="w")

    pages = ttk.Notebook(root)
    pages.grid(row=2, column=0, columnspan=4, sticky="nsew", padx=8, pady=4)

    def hex_dec_row(parent: tk.Widget, label: str, h: tk.StringVar, d: tk.StringVar, r: int) -> None:
        ttk.Label(parent, text=label).grid(row=r, column=0, sticky="w", padx=4, pady=2)
        ttk.Label(parent, text="Hex").grid(row=r, column=1, sticky="e")
        ttk.Entry(parent, textvariable=h, width=8).grid(row=r, column=2, padx=2)
        ttk.Label(parent, text="Decimal").grid(row=r, column=3, sticky="e")
        ttk.Entry(parent, textvariable=d, width=6).grid(row=r, column=4, padx=2)

    p_pat = ttk.Frame(pages)
    pages.add(p_pat, text="pattern")
    hex_dec_row(p_pat, "Packed D0–D7 byte", hex_s, dec_s, 0)
    ttk.Label(p_pat, text="Example: hex 0x54 = decimal 84. Decimal 54 = hex 0x36.").grid(
        row=1, column=0, columnspan=5, sticky="w", padx=4
    )

    p_i2c = ttk.Frame(pages)
    pages.add(p_i2c, text="i2c")
    hex_dec_row(p_i2c, "Address (AND)", i2c_addr_hex, i2c_addr_dec, 0)
    hex_dec_row(p_i2c, "Data", i2c_data_hex, i2c_data_dec, 1)

    p_spi = ttk.Frame(pages)
    pages.add(p_spi, text="spi")
    hex_dec_row(p_spi, "SPI data", spi_hex, spi_dec, 0)

    p_uart = ttk.Frame(pages)
    pages.add(p_uart, text="uart")
    hex_dec_row(p_uart, "UART data", uart_hex, uart_dec, 0)
    ttk.Label(p_uart, text="Pin").grid(row=1, column=0, sticky="w", padx=4)
    ttk.Combobox(p_uart, textvariable=uart_pin, values=("rx", "tx"), state="readonly", width=6).grid(
        row=1, column=2, sticky="w"
    )

    p_par = ttk.Frame(pages)
    pages.add(p_par, text="parallel")
    hex_dec_row(p_par, "Parallel 8-bit", par_hex, par_dec, 0)

    proto_to_tab = {"pattern": 0, "i2c": 1, "spi": 2, "uart": 3, "parallel": 4}

    def on_proto(*_a: object) -> None:
        pages.select(proto_to_tab.get(proto.get(), 0))

    proto.trace_add("write", on_proto)
    on_proto()

    ttk.Label(root, text="Trigger line % of window").grid(row=3, column=0, sticky="w", padx=8)
    ttk.Scale(root, from_=0, to=100, variable=line, orient="horizontal").grid(
        row=3, column=1, columnspan=2, sticky="ew"
    )
    pct_lbl = ttk.Label(root, text=f"{line.get()}%")
    pct_lbl.grid(row=3, column=3, sticky="w")

    def on_line(*_a: object) -> None:
        pct_lbl.config(text=f"{int(line.get())}%")

    line.trace_add("write", on_line)
    hw = ttk.LabelFrame(root, text="FPGA hardware stages (1–4). Tokens: x 0 1 r f e")
    hw.grid(row=4, column=0, columnspan=4, sticky="ew", padx=8, pady=4)
    ttk.Checkbutton(hw, text="Use recipe stages on Run (CFG 0x03)", variable=hw_enable).grid(
        row=0, column=0, columnspan=4, sticky="w"
    )
    ttk.Label(hw, text="Stages").grid(row=1, column=0, sticky="w")
    ttk.Spinbox(hw, from_=1, to=4, textvariable=n_stages, width=4).grid(row=1, column=1, sticky="w")
    for s in range(4):
        ttk.Label(hw, text=f"S{s}").grid(row=2 + s, column=0, sticky="w")
        for c in range(8):
            ttk.Combobox(
                hw, textvariable=stage_ch[s][c], values=("x", "0", "1", "r", "f", "e"),
                width=3, state="readonly",
            ).grid(row=2 + s, column=1 + c, padx=1)
        ttk.Label(hw, text="pmin").grid(row=2 + s, column=9)
        ttk.Entry(hw, textvariable=stage_pmin[s], width=6).grid(row=2 + s, column=10)
        ttk.Label(hw, text="pmax").grid(row=2 + s, column=11)
        ttk.Entry(hw, textvariable=stage_pmax[s], width=6).grid(row=2 + s, column=12)

    ttk.Label(
        root,
        text="PulseView channel triggers still map in the pvla driver. Decoder match stays host-side.",
    ).grid(row=5, column=0, columnspan=4, sticky="w", padx=8, pady=4)

    def collect() -> dict:
        stages = []
        n = max(1, min(4, int(n_stages.get())))
        for s in range(n):
            stages.append({
                "ch": [parse_ch_token(stage_ch[s][c].get()) for c in range(8)],
                "pulse_min": int(stage_pmin[s].get() or 0),
                "pulse_max": int(stage_pmax[s].get() or 0),
            })
        return validate(
            {
                "protocol": proto.get(),
                "trigger_line_pct": int(line.get()),
                "pattern": {"hex": hex_s.get()},
                "hw_enable": bool(hw_enable.get()),
                "hw_stages": stages,
                "i2c": {
                    "address": {"hex": i2c_addr_hex.get()},
                    "data": {"hex": i2c_data_hex.get()},
                },
                "spi": {"data": {"hex": spi_hex.get()}},
                "uart": {"data": {"hex": uart_hex.get()}, "pin": uart_pin.get()},
                "parallel": {"value": {"hex": par_hex.get()}},
            },
            driver=driver,
        )

    def on_save() -> None:
        try:
            save(collect(), path, driver=driver)
        except ValueError as e:
            messagebox.showerror("PVLA trigger", str(e))
            return
        root.destroy()

    ttk.Button(root, text="Save recipe", command=on_save).grid(
        row=6, column=0, padx=8, pady=8, sticky="w"
    )
    ttk.Button(root, text="Cancel", command=root.destroy).grid(
        row=6, column=1, padx=8, pady=8, sticky="w"
    )
    root.mainloop()
    return 0


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description="PVLA one-shot pattern / decoder trigger")
    p.add_argument("--driver", default=os.environ.get("PVLA_DRIVER", DRIVER_PVLA))
    p.add_argument("--recipe", default=recipe_path())
    p.add_argument("--print-default", "--print-recipe", action="store_true")
    p.add_argument("--self-test", action="store_true")
    p.add_argument("--match-bytes", help="comma-separated packed samples, e.g. 0,1,2,0x54")
    args = p.parse_args(argv)

    if args.driver in BLOCKED_DRIVERS:
        print(
            f"{args.driver} keeps the stock USB backend; PVLA trigger applet is pvla-only",
            file=sys.stderr,
        )
        return 2
    if args.self_test:
        rec = default_recipe()
        assert rec["mode"] == "one-shot"
        assert rec["protocol"] == "pattern"
        assert rec["pattern"]["value"] == 0x54
        assert rec["pattern"]["hex"] == "0x54"
        assert rec["pattern"]["decimal"] == 84
        assert rec["fpga"]["pattern_unit"] is True
        assert rec["fpga"]["out_cmd"] is True
        assert rec["hw_enable"] is True
        assert len(rec["hw_stages"]) == 1
        four = validate({
            "hw_stages": [
                {"ch": "rxxxxxxx", "pulse_min": 0, "pulse_max": 0},
                {"ch": "x1xxxxxx", "pulse_min": 3, "pulse_max": 8},
                {"ch": "xxfxxxxx"},
                {"ch": "xxxe xxxx".replace(" ", ""), "pulse_min": 2},
            ]
        })
        assert len(four["hw_stages"]) == 4
        assert four["hw_stages"][1]["pulse_min"] == 3
        assert parse_u8("0x54") == 84
        assert parse_u8("54") == 54
        assert parse_u8("84") == 84
        assert parse_u8("54h") == 0x54
        samples = list(range(0x60))
        hit = find_match(rec, samples=samples)
        assert hit["matched"] and hit["match_sample"] == 0x54
        i2c_rec = validate({"protocol": "i2c", "i2c": {"address": "0x50", "data": 0x12}})
        i2c_hit = find_match(
            i2c_rec,
            annotations=[
                {"pd": "i2c", "cls": "address", "value": 0x50, "ss": 10},
                {"pd": "i2c", "cls": "data", "value": 0x12, "ss": 20},
            ],
        )
        assert i2c_hit["matched"] and i2c_hit["match_sample"] == 20
        miss = find_match(
            i2c_rec,
            annotations=[
                {"pd": "i2c", "cls": "address", "value": 0x51, "ss": 10},
                {"pd": "i2c", "cls": "data", "value": 0x12, "ss": 20},
            ],
        )
        assert not miss["matched"]
        save(rec, args.recipe, driver=args.driver)
        print("PASS pvla trigger self-test")
        return 0
    if args.print_default:
        import json

        print(json.dumps(default_recipe(), indent=2))
        return 0
    if args.match_bytes is not None:
        rec = load(args.recipe, driver=args.driver)
        samples = [parse_u8(x) for x in args.match_bytes.split(",") if x.strip() != ""]
        print(find_match(rec, samples=samples))
        return 0
    try:
        return _tk_main(args.driver, args.recipe)
    except Exception as e:  # noqa: BLE001 — headless / no display
        print(f"GUI unavailable ({e}); recipe at {args.recipe}", file=sys.stderr)
        save(default_recipe(), args.recipe, driver=args.driver)
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
