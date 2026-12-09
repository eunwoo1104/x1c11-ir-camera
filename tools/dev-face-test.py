#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Offline test of YuNet detection + SFace recognition on a raw IR capture.
# usage: .venv/bin/python tools/dev-face-test.py captures/<dir> [captures/<other dir>]
import os, sys
import numpy as np, cv2

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "userspace"))
import irface  # noqa: E402

def frames(d):
	raw = np.fromfile(os.path.join(d, "ir.y10"), dtype=np.uint16)
	n = raw.size // (irface.STRIDE // 2 * irface.H)
	return raw[: n * irface.H * irface.STRIDE // 2].reshape(n, irface.H, irface.STRIDE // 2)[:, :, : irface.W] & 0x3FF

eng = irface.Engine(os.path.join(ROOT, "models"))
caps = sys.argv[1:]
embs = {}
for d in caps:
	fs = frames(d)
	found, e = 0, []
	for i, raw in enumerate(fs):
		face = eng.detect(raw)
		if face is None:
			continue
		found += 1
		e.append(eng.embed(raw, face))
		if i == len(fs) - 1:
			x, y, w, h = face[:4].astype(int)
			print(f"  last frame face box x={x} y={y} w={w} h={h} score={face[14]:.2f}")
	print(f"{d}: {len(fs)} frames, face found in {found}")
	if e:
		e = np.array(e)
		sims = [float(eng.match(e[0], v)) for v in e[1:]]
		print(f"  self-similarity vs first frame: min {min(sims, default=1):.3f}  mean {np.mean(sims or [1]):.3f}")
		embs[d] = e
if len(embs) == 2:
	a, b = list(embs.values())
	print(f"cross-capture similarity: {float(eng.match(a[0], b[-1])):.3f}")
print(f"match threshold (SFace cosine): {irface.MATCH_THRESHOLD}")
