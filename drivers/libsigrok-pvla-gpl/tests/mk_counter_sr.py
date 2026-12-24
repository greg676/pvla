#!/usr/bin/env python3
"""Write a 256-sample packed-counter .sr (D0–D7, 200 MHz, unitsize=1)."""
import os
import sys
import zipfile

PROBES = ["D0", "D1", "D2", "D3", "D4", "D5", "D6", "D7"]


def write_sr(path):
	samples = bytes(range(256))
	meta = [
		"[global]",
		"sigrok version=0.5.2",
		"",
		"[device 1]",
		"capturefile=logic-1",
		"total probes=8",
		"samplerate=200 MHz",
		"total analog=0",
	]
	for i, name in enumerate(PROBES, 1):
		meta.append("probe%d=%s" % (i, name))
	meta.append("unitsize=1")
	metadata = "\n".join(meta) + "\n"
	os.makedirs(os.path.dirname(os.path.abspath(path)) or ".", exist_ok=True)
	with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
		zf.writestr("version", "2")
		zf.writestr("metadata", metadata)
		zf.writestr("logic-1-1", samples)


if __name__ == "__main__":
	out = sys.argv[1] if len(sys.argv) > 1 else "session/counter.sr"
	write_sr(out)
	print("wrote", out)
