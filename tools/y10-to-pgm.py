#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
# Raw Y10 frames (16-bit LE, 10 valid bits, padded lines) -> 8-bit PGM images.
# Stdlib only. Prints per-frame stats so a black / stuck stream is obvious.
# usage: y10-to-pgm.py RAW WIDTH HEIGHT BYTESPERLINE OUTPREFIX [EVERY]
import array, sys

raw, w, h, bpl, prefix = sys.argv[1], *map(int, sys.argv[2:5]), sys.argv[5]
every = int(sys.argv[6]) if len(sys.argv) > 6 else 10
frame = bpl * h
data = open(raw, "rb").read()
n = len(data) // frame
print(f"{n} frames of {w}x{h} (bytesperline {bpl}), {len(data) % frame} trailing bytes")
# Same tone curve as cloc-ir-convert: black level 64, 336 counts -> 0..255, gamma 0.6
lut = bytes(round(255 * min(max((v - 64) / 336, 0.0), 1.0) ** 0.6) for v in range(1024))
for i in range(n):
	px = array.array("H", data[i * frame:(i + 1) * frame])
	if sys.byteorder != "little":
		px.byteswap()
	stride = bpl // 2
	vals = [px[y * stride + x] & 0x3FF for y in range(h) for x in range(w)]
	mean = sum(vals) / len(vals)
	print(f"  frame {i:3d}: mean {mean:6.1f}  min {min(vals):4d}  max {max(vals):4d}")
	if i % every == 0 or i == n - 1:
		with open(f"{prefix}_{i:03d}.pgm", "wb") as f:
			f.write(b"P5 %d %d 255\n" % (w, h) + bytes(lut[v] for v in vals))
