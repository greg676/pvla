#!/usr/bin/env python3
"""PVLA FT601 OUT/IN control protocol (MIT).

Every host OUT word is little-endian, BE=0xF, magic 0x50 in [31:24].

CFG (opcode 0x03) is multi-word:
  W0  [7:0]=0x03 [15:8]=trig_pct [20]=immediate [23:21]=n_stages [31:24]=0x50
  W1  pre-trigger samples
  W2  post-trigger samples
  then 3 words per stage:
    S0  level_val[15:0] | level_care[31:16]
    S1  edge_kind, 2 bits/channel (00 none, 01 rise, 10 fall, 11 both)
    S2  pulse_min[15:0] | pulse_max[31:16]

ARM 0x01 / QUERY 0x02 / ABORT 0x00 keep the legacy one-word shape
(pattern in [15:8], pct in [23:16]) so a single-stage 8-bit level ARM
still works.

Status IN is 4 words: compat flags+lock_index, overflow_cnt, drop_cnt,
trigger sample index.
"""
from __future__ import annotations

from typing import Iterable, List, Mapping, Sequence

CMD_MAGIC = 0x50
CMD_ABORT = 0x00
CMD_ARM = 0x01
CMD_QUERY = 0x02
CMD_CFG = 0x03

EDGE_NONE = 0
EDGE_RISE = 1
EDGE_FALL = 2
EDGE_BOTH = 3

LEVEL_LOW = 0
LEVEL_HIGH = 1
LEVEL_X = 2


def _u32(word: int) -> bytes:
    return int(word & 0xFFFFFFFF).to_bytes(4, "little")


def pack_out_cmd(opcode: int, pattern: int = 0, pct: int = 50) -> bytes:
    pct_u = max(0, min(100, int(pct)))
    word = (
        (int(opcode) & 0xFF)
        | ((int(pattern) & 0xFF) << 8)
        | (pct_u << 16)
        | (CMD_MAGIC << 24)
    )
    return _u32(word)


def encode_level_word(levels: Sequence[int]) -> int:
    """levels: 0 low, 1 high, 2 don't-care. Returns val | care<<16."""
    val = 0
    care = 0
    for i, lv in enumerate(list(levels)[:16]):
        if int(lv) == LEVEL_X:
            continue
        care |= 1 << i
        if int(lv) == LEVEL_HIGH:
            val |= 1 << i
    return (val & 0xFFFF) | ((care & 0xFFFF) << 16)


def encode_edge_word(edges: Sequence[int]) -> int:
    word = 0
    for i, ek in enumerate(list(edges)[:16]):
        word |= (int(ek) & 0x3) << (i * 2)
    return word & 0xFFFFFFFF


def pack_cfg(
    stages: Sequence[Mapping[str, object]],
    *,
    pretrig: int,
    posttrig: int,
    pct: int = 50,
    immediate: bool = False,
) -> bytes:
    n = 0 if immediate else max(1, min(4, len(stages) or 1))
    pct_u = max(0, min(100, int(pct)))
    w0 = (
        CMD_CFG
        | (pct_u << 8)
        | ((1 if immediate else 0) << 20)
        | ((n & 0x7) << 21)
        | (CMD_MAGIC << 24)
    )
    words = [w0, int(pretrig) & 0xFFFFFFFF, int(posttrig) & 0xFFFFFFFF]
    use = [] if immediate else list(stages)[:n]
    if not immediate and not use:
        use = [{"levels": [LEVEL_X] * 8, "edges": [EDGE_NONE] * 8,
                "pulse_min": 0, "pulse_max": 0}]
        n = 1
        words[0] = (
            CMD_CFG | (pct_u << 8) | ((n & 0x7) << 21) | (CMD_MAGIC << 24)
        )
    for st in use:
        levels = list(st.get("levels") or [LEVEL_X] * 16)
        edges = list(st.get("edges") or [EDGE_NONE] * 16)
        pmin = int(st.get("pulse_min") or 0) & 0xFFFF
        pmax = int(st.get("pulse_max") or 0) & 0xFFFF
        words.append(encode_level_word(levels))
        words.append(encode_edge_word(edges))
        words.append(pmin | (pmax << 16))
    return b"".join(_u32(w) for w in words)


def unpack_cfg_header(word: int) -> dict:
    if ((word >> 24) & 0xFF) != CMD_MAGIC:
        raise ValueError("CFG magic is not 0x50")
    if (word & 0xFF) != CMD_CFG:
        raise ValueError("not a CFG opcode")
    return {
        "opcode": CMD_CFG,
        "pct": (word >> 8) & 0xFF,
        "immediate": bool(word & (1 << 20)),
        "n_stages": (word >> 21) & 0x7,
    }


def unpack_status_words(words: Sequence[int]) -> dict:
    if not words:
        raise ValueError("need at least one status word")
    w0 = int(words[0])
    idx = (w0 >> 16) & 0xFFFF
    out = {
        "locked": bool(w0 & 1),
        "overflow": bool(w0 & 2),
        "dumped": bool(w0 & 4),
        "will_arm": bool(w0 & 8),
        "pattern": (w0 >> 8) & 0xFF,
        "lock_index": None if idx == 0xFFFF else idx,
        "overflow_cnt": int(words[1]) if len(words) > 1 else 0,
        "drop_cnt": int(words[2]) if len(words) > 2 else 0,
        "trigger_index": int(words[3]) if len(words) > 3 else (
            None if idx == 0xFFFF else idx
        ),
    }
    return out


def cfg_word_count(n_stages: int, immediate: bool = False) -> int:
    n = 0 if immediate else max(1, min(4, int(n_stages)))
    return 3 + 3 * n


def words_from_bytes(buf: bytes) -> List[int]:
    return [int.from_bytes(buf[i:i + 4], "little") for i in range(0, len(buf), 4)]


def pattern_stage(pattern: int, width: int = 8) -> dict:
    levels = [LEVEL_X] * 16
    edges = [EDGE_NONE] * 16
    for i in range(min(width, 16)):
        levels[i] = LEVEL_HIGH if (int(pattern) >> i) & 1 else LEVEL_LOW
    return {
        "levels": levels,
        "edges": edges,
        "pulse_min": 0,
        "pulse_max": 0,
    }
