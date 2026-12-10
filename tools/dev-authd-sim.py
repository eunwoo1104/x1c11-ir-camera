#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Run x1c11-face-authd's session logic without hardware: frames come from two raw
# captures (illuminator on / off) and the LED is simulated by switching between them.
# usage: .venv/bin/python tools/dev-authd-sim.py captures/<led dir> captures/<no-led dir>
import importlib.machinery, importlib.util, os, sys, tempfile, threading, time
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "userspace"))
tmp = tempfile.mkdtemp()
conf = os.path.join(tmp, "x1c11-ir.conf")
open(conf, "w").write(f"MODEL_DIR={ROOT}/models\nDB_DIR={tmp}/faces\nSOCKET={tmp}/face.sock\n")
os.environ["X1C11_IR_CONF"] = conf

loader = importlib.machinery.SourceFileLoader("authd", os.path.join(ROOT, "userspace", "x1c11-face-authd"))
spec = importlib.util.spec_from_loader("authd", loader)
authd = importlib.util.module_from_spec(spec)
loader.exec_module(authd)
irface = authd.irface


def load(d):
	raw = np.fromfile(os.path.join(d, "ir.y10"), dtype=np.uint16)
	n = raw.size // (irface.STRIDE // 2 * irface.H)
	return raw[: n * irface.H * irface.STRIDE // 2].reshape(n, irface.H, irface.STRIDE // 2)[:, :, : irface.W] & 0x3FF


ON, OFF = load(sys.argv[1]), load(sys.argv[2])
STATE = {"led": False}


class FakeLED:
	def __init__(self, *a): pass
	def on(self): STATE["led"] = True
	def off(self): STATE["led"] = False


class FakeCamera:
	def __enter__(self):
		self.seq, self.i = 0, 0
		return self
	def frame_after(self, seq, timeout=1.0):
		time.sleep(1 / 30)
		self.i += 1
		src = ON if STATE["led"] else OFF
		self.seq = max(self.seq, seq) + 1
		return self.seq, src[self.i % len(src)]
	def __exit__(self, *a): pass


authd.Camera = FakeCamera
authd.irled.LM3643 = FakeLED

for name, kw in (("enroll", {"enroll": True, "label": "sim"}), ("auth", {})):
	ok, why, info = authd.session("simuser", **kw)
	print(f"{name}: ok={ok} result={why} {info}")
print(f"LED left on: {STATE['led']}")

# A face that is lit only by the room (illuminator ignored) must not pass liveness.
FakeLED.off = lambda self: STATE.__setitem__("led", True)
ok, why, info = authd.session("simuser")
print(f"no-blink (spoof-like): ok={ok} result={why} {info}")

# Wrong person: replace the enrolled embeddings with random ones.
emb, labels = authd.db_load("simuser")
rng = np.random.default_rng(1)
fake = rng.normal(size=emb.shape).astype(np.float32)
authd.db_save("simuser", fake / np.linalg.norm(fake, axis=1, keepdims=True), labels)
FakeLED.off = lambda self: STATE.__setitem__("led", False)
ok, why, info = authd.session("simuser")
print(f"other person: ok={ok} result={why} {info}")

# A glitch on the first blink only (emitter stays lit when it should go dark): the
# first liveness check fails, the retry within the deadline must pass.
FakeLED.off = lambda self: STATE.__setitem__("led", False)
os.unlink(authd.db_path("simuser"))
authd.session("simuser", enroll=True, label="sim")
calls = {"n": 0}
def flaky_off(self):
	calls["n"] += 1
	STATE["led"] = calls["n"] == 1      # first off() is ignored
FakeLED.off = flaky_off
ok, why, info = authd.session("simuser")
print(f"glitch on first blink: ok={ok} result={why} tries={len(info.get('liveness', []))} ms={info['ms']}")
