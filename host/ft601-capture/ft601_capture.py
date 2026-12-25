#!/usr/bin/env python3
"""FT601 LA capture: ARM OUT → 4 KiB dump → QUERY OUT → status IN.

FPGA streams four 8-bit samples per 32-bit FT601 word through the PR #18
4 KiB PHY (DATA-before-WR), then holds WR. Host OUT is one 32-bit word
(BE=0xF): magic 0x50 | trigger_line_pct | pattern | opcode. Status IN is
one 32-bit word. --arm talks to the hard-trigger bitstream. Omit --arm
only against live TX-only SRAM 7c6dceb. --self-test needs no USB.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from typing import List, Optional, Sequence, Tuple

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "common"))
from ft601_usb import open_ft601  # noqa: E402

sys.path.insert(0, os.path.dirname(__file__))
from pvla_protocol import (  # noqa: E402
    CMD_ABORT,
    CMD_ARM,
    CMD_CFG,
    CMD_MAGIC,
    CMD_QUERY,
    EDGE_BOTH,
    EDGE_FALL,
    EDGE_NONE,
    EDGE_RISE,
    LEVEL_HIGH,
    LEVEL_LOW,
    LEVEL_X,
    cfg_word_count,
    pack_cfg,
    pack_out_cmd,
    pattern_stage,
    unpack_cfg_header,
    unpack_status_words,
    words_from_bytes,
)

WORD = 4
SAMPLE_RATE_HZ = 100_000_000
DEFAULT_PROBES = ("D0", "D1", "D2", "D3", "D4", "D5", "D6", "D7")
SRC_COUNTER = 0
SRC_WALKING = 1
def unpack_status(word: int) -> dict:
    return unpack_status_words([word])


def pack_word(s0: int, s1: int, s2: int, s3: int) -> int:
    return (s0 & 0xFF) | ((s1 & 0xFF) << 8) | ((s2 & 0xFF) << 16) | ((s3 & 0xFF) << 24)


def unpack_word(word: int) -> Tuple[int, int, int, int]:
    return (word & 0xFF, (word >> 8) & 0xFF, (word >> 16) & 0xFF, (word >> 24) & 0xFF)


def sample_at(idx: int, source: int) -> int:
    if source == SRC_WALKING:
        return 1 << (idx & 7)
    return idx & 0xFF


def expected_word(sample_base: int, source: int) -> int:
    return pack_word(
        sample_at(sample_base, source),
        sample_at(sample_base + 1, source),
        sample_at(sample_base + 2, source),
        sample_at(sample_base + 3, source),
    )


def bytes_to_words(buf: bytes) -> List[int]:
    return [int.from_bytes(buf[i:i + 4], "little") for i in range(0, len(buf), 4)]


def unpack_samples(buf: bytes) -> bytes:
    return buf


def samplerate_string(rate_hz: int) -> str:
    if rate_hz % 1_000_000 == 0:
        return f"{rate_hz // 1_000_000} MHz"
    if rate_hz % 1_000 == 0:
        return f"{rate_hz // 1_000} kHz"
    return f"{rate_hz} Hz"


def write_sr(
    path: str,
    samples: bytes,
    *,
    rate_hz: int = SAMPLE_RATE_HZ,
    probes: Sequence[str] = DEFAULT_PROBES,
    trigger_index: Optional[int] = None,
    trigger_stages: Optional[int] = None,
    pretrig_samples: Optional[int] = None,
) -> str:
    """Write a sigrok v2 session (.sr / srzip) PulseView 0.4.2 opens."""
    if len(probes) < 1 or len(probes) > 16:
        raise ValueError("need 1-16 probe names")
    unitsize = 1 if len(probes) <= 8 else 2
    lines = [
        "[global]",
        "sigrok version=0.5.2",
        "",
        "[device 1]",
        "capturefile=logic-1",
        f"total probes={len(probes)}",
        f"samplerate={samplerate_string(rate_hz)}",
        "total analog=0",
    ]
    for i, name in enumerate(probes, 1):
        lines.append(f"probe{i}={name}")
    lines.append(f"unitsize={unitsize}")
    if trigger_index is not None:
        lines.append(f"trigger_pos={int(trigger_index)}")
        lines.append(f"trigger_index={int(trigger_index)}")
    if trigger_stages is not None:
        lines.append(f"trigger_stages={int(trigger_stages)}")
    if pretrig_samples is not None:
        lines.append(f"pretrig_samples={int(pretrig_samples)}")
    metadata = "\n".join(lines) + "\n"
    parent = os.path.dirname(os.path.abspath(path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("version", "2")
        zf.writestr("metadata", metadata)
        zf.writestr("logic-1-1", samples)
    return path


def verify_packed(words: List[int], source: int, start_sample: int = 0
                  ) -> Tuple[int, int, Optional[Tuple[int, int, int]]]:
    ok = 0
    bad = 0
    first = None
    for i, value in enumerate(words):
        exp = expected_word(start_sample + i * 4, source)
        if value == exp:
            ok += 1
        else:
            if first is None:
                first = (i, value, exp)
            bad += 1
    return ok, bad, first


def fmt_first8(words: List[int]) -> str:
    show = words[:8]
    if not show:
        return "(none)"
    return " ".join(f"0x{w:08x}" for w in show)


def self_test() -> int:
    ctr = [expected_word(i * 4, SRC_COUNTER) for i in range(16)]
    if unpack_word(ctr[0]) != (0, 1, 2, 3) or unpack_word(ctr[1]) != (4, 5, 6, 7):
        print("self-test: counter packing is wrong", file=sys.stderr)
        return 1
    ok, bad, first = verify_packed(ctr, SRC_COUNTER)
    if ok != 16 or bad != 0:
        print("self-test: counter verify failed", file=sys.stderr)
        return 1
    shifted = [expected_word(0x44 + i * 4, SRC_COUNTER) for i in range(8)]
    ok, bad, first = verify_packed(shifted, SRC_COUNTER, start_sample=0x44)
    if ok != 8 or bad != 0:
        print("self-test: free-run origin verify failed", file=sys.stderr)
        return 1
    broken = list(ctr)
    broken[2] ^= 0x00000100
    ok, bad, first = verify_packed(broken, SRC_COUNTER)
    if bad != 1 or first is None or first[0] != 2:
        print(f"self-test: verifier did not fail closed (bad={bad} first={first})",
              file=sys.stderr)
        return 1
    walk = expected_word(0, SRC_WALKING)
    if unpack_word(walk) != (0x01, 0x02, 0x04, 0x08):
        print("self-test: walking word 0 packing is wrong", file=sys.stderr)
        return 1

    arm = pack_out_cmd(CMD_ARM, 0x54, 50)
    if arm != bytes([CMD_ARM, 0x54, 50, CMD_MAGIC]):
        print(f"self-test: OUT packet {arm!r}", file=sys.stderr)
        return 1
    st = unpack_status(0x0054_54_01)
    if not st["locked"] or st["pattern"] != 0x54 or st["lock_index"] != 0x54:
        print(f"self-test: status parse {st}", file=sys.stderr)
        return 1
    miss = unpack_status(0xFFFF_00_00)
    if miss["locked"] or miss["lock_index"] is not None:
        print(f"self-test: unlocked status {miss}", file=sys.stderr)
        return 1

    samples = bytes([i & 0xFF for i in range(64)])
    with tempfile.TemporaryDirectory() as tmp:
        sr_path = os.path.join(tmp, "counter.sr")
        write_sr(sr_path, samples, rate_hz=SAMPLE_RATE_HZ)
        with zipfile.ZipFile(sr_path) as zf:
            names = set(zf.namelist())
            if names != {"version", "metadata", "logic-1-1"}:
                print(f"self-test: .sr members {names}", file=sys.stderr)
                return 1
            if zf.read("version") != b"2":
                print("self-test: .sr version is not 2", file=sys.stderr)
                return 1
            meta = zf.read("metadata").decode()
            if "samplerate=100 MHz" not in meta or "probe1=D0" not in meta:
                print(f"self-test: .sr metadata {meta!r}", file=sys.stderr)
                return 1
            if zf.read("logic-1-1") != samples:
                print("self-test: .sr payload mismatch", file=sys.stderr)
                return 1
        cli = shutil.which("sigrok-cli")
        if cli:
            show = subprocess.run(
                [cli, "-i", sr_path, "--show"],
                check=False, capture_output=True, text=True,
            )
            if show.returncode != 0:
                print(f"self-test: sigrok-cli --show failed: {show.stderr}",
                      file=sys.stderr)
                return 1
            if "100000000" not in show.stdout and "100 MHz" not in show.stdout:
                print(f"self-test: sigrok-cli samplerate missing: {show.stdout}",
                      file=sys.stderr)
                return 1
            extra = _self_test_protocol()
            if extra:
                return extra
            print("self-test PASS (packer + .sr + protocol + sigrok-cli)")
            return 0
    extra = _self_test_protocol()
    if extra:
        return extra
    print("self-test PASS (packer + .sr + protocol; sigrok-cli not on PATH)")
    return 0


def _self_test_protocol() -> int:
    abort = pack_out_cmd(CMD_ABORT, 0, 0)
    query = pack_out_cmd(CMD_QUERY, 0x54, 25)
    if abort != bytes([CMD_ABORT, 0, 0, CMD_MAGIC]):
        print(f"self-test: ABORT frame {abort!r}", file=sys.stderr)
        return 1
    if query != bytes([CMD_QUERY, 0x54, 25, CMD_MAGIC]):
        print(f"self-test: QUERY frame {query!r}", file=sys.stderr)
        return 1

    stages = [
        {
            "levels": [LEVEL_HIGH] + [LEVEL_X] * 7,
            "edges": [EDGE_RISE] + [EDGE_NONE] * 7,
            "pulse_min": 0,
            "pulse_max": 0,
        },
        {
            "levels": [LEVEL_X, LEVEL_HIGH] + [LEVEL_X] * 6,
            "edges": [EDGE_NONE] * 8,
            "pulse_min": 3,
            "pulse_max": 8,
        },
        {
            "levels": [LEVEL_X] * 8,
            "edges": [EDGE_NONE, EDGE_NONE, EDGE_FALL] + [EDGE_NONE] * 5,
            "pulse_min": 0,
            "pulse_max": 0,
        },
        {
            "levels": [LEVEL_X] * 3 + [LEVEL_LOW] + [LEVEL_X] * 4,
            "edges": [EDGE_NONE] * 3 + [EDGE_BOTH] + [EDGE_NONE] * 4,
            "pulse_min": 2,
            "pulse_max": 0,
        },
    ]
    blob = pack_cfg(stages, pretrig=16384, posttrig=2048, pct=40)
    words = words_from_bytes(blob)
    if len(words) != cfg_word_count(4):
        print(f"self-test: CFG word count {len(words)}", file=sys.stderr)
        return 1
    hdr = unpack_cfg_header(words[0])
    if hdr["n_stages"] != 4 or hdr["pct"] != 40 or hdr["immediate"]:
        print(f"self-test: CFG header {hdr}", file=sys.stderr)
        return 1
    if words[1] != 16384 or words[2] != 2048:
        print(f"self-test: CFG depths {words[1:3]}", file=sys.stderr)
        return 1
    if (words[3] & 0xFFFF) != 0x0001 or ((words[3] >> 16) & 0xFFFF) != 0x0001:
        print(f"self-test: stage0 levels {words[3]:08x}", file=sys.stderr)
        return 1
    if (words[4] & 0x3) != EDGE_RISE:
        print(f"self-test: stage0 edge {words[4]:08x}", file=sys.stderr)
        return 1
    if (words[8] & 0xFFFF) != 3 or ((words[8] >> 16) & 0xFFFF) != 8:
        print(f"self-test: stage1 pulse {words[8]:08x}", file=sys.stderr)
        return 1

    imm = words_from_bytes(pack_cfg([], pretrig=16, posttrig=8, immediate=True))
    ih = unpack_cfg_header(imm[0])
    if not ih["immediate"] or ih["n_stages"] != 0 or len(imm) != 3:
        print(f"self-test: immediate CFG {ih} n={len(imm)}", file=sys.stderr)
        return 1

    st = unpack_status_words([0x0054_54_05, 7, 3, 80])
    if (not st["locked"] or not st["dumped"] or st["overflow_cnt"] != 7
            or st["drop_cnt"] != 3 or st["trigger_index"] != 80):
        print(f"self-test: multi-word status {st}", file=sys.stderr)
        return 1

    samples = bytes([i & 0xFF for i in range(64)])
    with tempfile.TemporaryDirectory() as tmp:
        sr_path = os.path.join(tmp, "trig.sr")
        write_sr(sr_path, samples, trigger_index=20, trigger_stages=4,
                 pretrig_samples=16)
        with zipfile.ZipFile(sr_path) as zf:
            meta = zf.read("metadata").decode()
            if "trigger_pos=20" not in meta or "trigger_stages=4" not in meta:
                print(f"self-test: .sr trigger metadata {meta!r}", file=sys.stderr)
                return 1
    _ = pattern_stage(0x54)
    spec = parse_stages_spec("0x20,0x40,0x60,0x80")
    if len(spec) != 4 or spec[0]["levels"][5] != LEVEL_HIGH:
        print(f"self-test: stages-spec {spec}", file=sys.stderr)
        return 1
    if dump_word_count(64, 64) != 33 or dump_word_count(64, 65) != 34:
        print("self-test: dump word count", file=sys.stderr)
        return 1
    if dump_word_count(16384, 2048) != 4609:
        print("self-test: default dump words", file=sys.stderr)
        return 1
    if dump_word_count(64, 64, immediate=True) != 17:
        print("self-test: immediate dump words", file=sys.stderr)
        return 1
    return 0


def try_sigrok(sr_path: str) -> None:
    cli = shutil.which("sigrok-cli")
    if not cli:
        print("sigrok-cli  : not on PATH")
        return
    show = subprocess.run(
        [cli, "-i", sr_path, "--show"],
        check=False, capture_output=True, text=True,
    )
    print("sigrok-cli  : --show")
    sys.stdout.write(show.stdout)
    if show.returncode != 0:
        sys.stderr.write(show.stderr)


def try_pulseview(sr_path: str) -> None:
    pv = shutil.which("pulseview")
    if not pv:
        print("pulseview   : not on PATH")
        return
    print(f"pulseview   : {pv} (not launched; open {sr_path})")


def parse_stages_spec(spec: str) -> list:
    """Parse '0x20,0x40' or '0x20:rise,0x40' into pattern stages."""
    stages = []
    for raw in spec.split(","):
        item = raw.strip()
        if not item:
            continue
        edge = "level"
        if ":" in item:
            item, edge = item.split(":", 1)
            edge = edge.strip().lower()
        stage = pattern_stage(int(item, 0))
        if edge in ("rise", "rising"):
            stage["edges"] = [EDGE_RISE] + [EDGE_NONE] * 15
        elif edge in ("fall", "falling"):
            stage["edges"] = [EDGE_FALL] + [EDGE_NONE] * 15
        elif edge in ("both",):
            stage["edges"] = [EDGE_BOTH] + [EDGE_NONE] * 15
        elif edge not in ("level", ""):
            raise ValueError(f"unknown stage edge {edge!r}")
        stages.append(stage)
    if not stages or len(stages) > 4:
        raise ValueError("stages spec needs 1-4 stages")
    return stages


def dump_word_count(pretrig: int, posttrig: int, *, immediate: bool = False,
                    spw: int = 4) -> int:
    """Match FPGA window_words: pre/spw + 1 + ceil(post/spw). Immediate pre=0."""
    pre_words = 0 if immediate else (int(pretrig) // spw)
    post_words = (int(posttrig) + spw - 1) // spw
    return pre_words + 1 + post_words


def _cli_stages(args: argparse.Namespace) -> list:
    if args.immediate:
        return []
    if getattr(args, "stages_spec", None):
        return parse_stages_spec(args.stages_spec)
    if getattr(args, "stage", None):
        return parse_stages_spec(",".join(args.stage))
    stages = [pattern_stage(args.pattern_byte)]
    while len(stages) < args.stages:
        stages.append({
            "levels": [LEVEL_X] * 16,
            "edges": [EDGE_NONE] * 16,
            "pulse_min": 0,
            "pulse_max": 0,
        })
    return stages[: args.stages]


def run_hw(args: argparse.Namespace) -> int:
    source = SRC_WALKING if args.pattern == "walking" else SRC_COUNTER
    try:
        dev = open_ft601(index=args.index, timeout_ms=args.timeout_ms,
                         backend=args.backend)
    except FileNotFoundError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    nwords = args.bytes // WORD
    chunk_bytes = args.chunk_bytes if args.chunk_bytes else 4096
    chunk = min(chunk_bytes // WORD, nwords)
    bytes_done = 0
    payload = bytearray()
    first_words: List[int] = []
    last_status = None
    t0 = time.perf_counter()

    try:
        if args.abort:
            dev.write(pack_out_cmd(CMD_ABORT, args.pattern_byte, args.trig_pct))
            time.sleep(0.002)
            dev.write(pack_out_cmd(CMD_QUERY, args.pattern_byte, args.trig_pct))
            st_raw = dev.read(4 * WORD)
            last_status = unpack_status_words(bytes_to_words(st_raw))
            print(f"status      : {last_status}")
            return 0
        if args.query:
            dev.write(pack_out_cmd(CMD_QUERY, args.pattern_byte, args.trig_pct))
            st_raw = dev.read(4 * WORD)
            last_status = unpack_status_words(bytes_to_words(st_raw))
            print(f"status      : {last_status}")
            return 0
        if args.arm:
            stages = _cli_stages(args)
            if stages or args.immediate:
                dev.write(pack_cfg(
                    stages,
                    pretrig=args.pretrig,
                    posttrig=args.posttrig,
                    pct=args.trig_pct,
                    immediate=args.immediate,
                ))
                dev.write(pack_out_cmd(CMD_QUERY, args.pattern_byte, args.trig_pct))
                st_raw = dev.read(4 * WORD)
                last_status = unpack_status_words(bytes_to_words(st_raw))
            dev.write(pack_out_cmd(CMD_ARM, args.pattern_byte, args.trig_pct))
            # Exact FPGA window. Never issue an oversized D3XX read.
            dump_words = dump_word_count(
                args.pretrig, args.posttrig, immediate=args.immediate, spw=4
            )
            dump_bytes = dump_words * WORD
            raw = dev.read(dump_bytes)
            if len(raw) != dump_bytes:
                raise RuntimeError(
                    f"short dump {len(raw)} of {dump_bytes} bytes"
                )
            payload.extend(raw)
            bytes_done = len(raw)
            # Status is QUERY-only. Never read trailing words from the dump.
            dev.write(pack_out_cmd(CMD_QUERY, args.pattern_byte, args.trig_pct))
            st_raw = dev.read(4 * WORD)
            if len(st_raw) == 4 * WORD:
                last_status = unpack_status_words(bytes_to_words(st_raw))
        else:
            while bytes_done < args.bytes:
                this = min(chunk, (args.bytes - bytes_done) // WORD)
                try:
                    raw = dev.read(this * WORD)
                except RuntimeError as exc:
                    print(f"error: {exc}", file=sys.stderr)
                    break
                if len(raw) % WORD != 0:
                    print(f"error: odd read {len(raw)} bytes", file=sys.stderr)
                    break
                got = bytes_to_words(raw)
                if len(first_words) < 8:
                    first_words.extend(got[: 8 - len(first_words)])
                payload.extend(raw)
                bytes_done += len(raw)
                if len(got) != this:
                    break
    finally:
        dev.close()

    dt = time.perf_counter() - t0
    samples = unpack_samples(bytes(payload))
    words = bytes_to_words(bytes(payload))
    words_ok = words_bad = 0
    first_bad = None
    start_sample = 0
    if args.pattern != "none" and words:
        start_sample = unpack_word(words[0])[0]
        words_ok, words_bad, first_bad = verify_packed(
            words, source, start_sample=start_sample
        )

    print("mode        : la-capture (CFG/ARM OUT, window dump, 4-word status IN)"
          if args.arm else "mode        : la-capture (host IN, 4 KiB PHY bursts)")
    if last_status is not None:
        print(f"status      : {last_status}")
    print(f"first_8     : {fmt_first8(first_words)}")
    print(f"bytes       : {bytes_done}")
    print(f"samples     : {len(samples)}")
    print(f"start_sample: {start_sample} (0x{start_sample:02x})")
    print(f"seconds     : {dt:.4f}")
    if dt > 0:
        print(f"throughput  : {bytes_done / (1024 * 1024) / dt:.2f} MiB/s")
    print(f"words_ok    : {words_ok}")
    print(f"words_bad   : {words_bad}")
    if first_bad:
        idx, got_v, exp = first_bad
        print(f"first_bad   : word={idx} got=0x{got_v:08x} exp=0x{exp:08x}")

    if args.dump:
        os.makedirs(os.path.dirname(os.path.abspath(args.dump)) or ".", exist_ok=True)
        with open(args.dump, "wb") as f:
            f.write(samples)
        print(f"dump        : {args.dump}")

    sr_path = args.sr
    if sr_path:
        trig_idx = None
        if last_status is not None:
            trig_idx = last_status.get("trigger_index")
        write_sr(
            sr_path, samples, rate_hz=args.rate,
            trigger_index=trig_idx,
            trigger_stages=args.stages if args.arm else None,
            pretrig_samples=args.pretrig if args.arm else None,
        )
        print(f"sr          : {sr_path}")
        try_sigrok(sr_path)
        try_pulseview(sr_path)

    expect = bytes_done if args.arm else args.bytes
    if words_bad or bytes_done != expect or (not args.arm and bytes_done != args.bytes):
        print("FAIL: mismatch or incomplete transfer", file=sys.stderr)
        return 1
    print("PASS")
    return 0


def main() -> int:
    p = argparse.ArgumentParser(
        description="FT601 LA capture → PulseView .sr (libusb, D3XX optional)")
    p.add_argument("--bytes", type=int, default=16 * 1024)
    p.add_argument("--index", type=int, default=0)
    p.add_argument("--timeout-ms", type=int, default=5000)
    p.add_argument("--chunk-bytes", type=int, default=4096,
                   help="host IN size; PHY writes 4 KiB transactions")
    p.add_argument("--backend", choices=("auto", "libusb", "d3xx"), default="auto")
    p.add_argument("--pattern", choices=("counter", "walking", "none"), default="counter")
    p.add_argument("--dump", metavar="FILE", help="write unpacked 8-bit samples")
    p.add_argument("--sr", metavar="FILE", help="write sigrok v2 PulseView session")
    p.add_argument("--rate", type=int, default=SAMPLE_RATE_HZ)
    p.add_argument("--self-test", action="store_true")
    p.add_argument("--arm", action="store_true",
                   help="OUT ARM, IN 4 KiB, OUT QUERY, IN status (hard-trigger PHY)")
    p.add_argument("--pattern-byte", type=lambda s: int(s, 0), default=0x54,
                   help="8-bit fabric compare value (default 0x54)")
    p.add_argument("--trig-pct", type=int, default=50,
                   help="trigger_line_pct 0-100 (pre-trigger window percent)")
    p.add_argument("--pretrig", type=int, default=16384,
                   help="pre-trigger samples (default 16384)")
    p.add_argument("--posttrig", type=int, default=2048,
                   help="post-trigger samples (default 2048)")
    p.add_argument("--stages", type=int, default=1, choices=(1, 2, 3, 4),
                   help="sequential hardware trigger stages (1-4)")
    p.add_argument("--stage", action="append", default=[],
                   help="per-stage pattern, repeatable: --stage 0x20 --stage 0x40")
    p.add_argument("--stages-spec", default="",
                   help="comma-separated stage patterns, e.g. 0x20,0x40,0x60,0x80")
    p.add_argument("--immediate", action="store_true",
                   help="CFG immediate trigger (first sample after ARM)")
    p.add_argument("--query", action="store_true", help="OUT QUERY, IN 4 status words")
    p.add_argument("--abort", action="store_true", help="OUT ABORT, IN 4 status words")
    args = p.parse_args()
    if args.self_test:
        return self_test()
    if args.bytes < WORD or args.bytes % WORD:
        print("error: --bytes must be a positive multiple of 4", file=sys.stderr)
        return 2
    return run_hw(args)


if __name__ == "__main__":
    sys.exit(main())
