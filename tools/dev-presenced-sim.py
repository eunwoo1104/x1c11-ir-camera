#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Replay recordings made by tools/dev-presence-probe.sh through x1c11-presenced's decision
# logic (no hardware, no root): prints when it would lock, dim, undim or wake the lock screen
# ("wake" is listed for every "somebody appeared"; the service only acts on it while locked).
# usage: tools/dev-presenced-sim.py [--lock-delay S] [--dim-delay S] build/presence-probe-<time> ...
import glob, importlib.machinery, importlib.util, os, re, struct, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("X1C11_PRESENCE_CONF", "/nonexistent")
loader = importlib.machinery.SourceFileLoader("presenced", os.path.join(ROOT, "userspace", "x1c11-presenced"))
spec = importlib.util.spec_from_loader("presenced", loader)
presenced = importlib.util.module_from_spec(spec)
loader.exec_module(presenced)


def records(path):
	"""(time in s, payload) of every pushed report in a .bin file."""
	blob, off, out = open(path, "rb").read(), 0, []
	while off + 16 <= len(blob):
		_usage, ts, length = struct.unpack_from("<IQI", blob, off)
		report = blob[off + 16:off + 16 + length]
		off += 16 + length
		payload = presenced.pushed_payload(report) if len(report) == length else None
		if payload:
			out.append((ts / 1e9, payload))
	return out


def replay(base, lock_delay, dim_delay):
	"""Returns [(seconds after the first report, action)]."""
	names = {}
	for line in open(base + ".log"):
		m = re.match(r"# sensor (HID-SENSOR-2000e1\.\d+\.auto) = (.*)", line)
		if m:
			names[m.group(2)] = m.group(1)
	def of(prefix):
		dev = next(d for n, d in names.items() if n.startswith(prefix))
		return records(f"{base}.{dev}.bin")
	events = [(t, "avail", p) for t, p in of(presenced.AVAIL_NAME)] + [(t, "leave", p) for t, p in of(presenced.LEAVE_NAME)]
	every = [t for f in glob.glob(base + ".HID-SENSOR-*.bin") for t, _ in records(f)]
	if not every:
		return None
	t0, end = min(every), max(every)
	eng = presenced.Engine(lock=True, lock_delay=lock_delay, dim=True, dim_delay=dim_delay)
	out, now = [], t0
	events.sort(key=lambda e: e[0])
	events.append((end, "end", b""))
	for t, kind, p in events:
		while True:                     # let countdowns that end before this event fire
			d = eng.deadline()
			if d is None or d > t:
				break
			now = max(now, d)
			out += [(now - t0, a) for a in eng.poll(now)]
		now = t
		if kind == "avail":
			eng.on_avail(now, p[0])
		elif kind == "leave" and len(p) >= 7:
			eng.on_leave(now, p[0], p[6])
		out += [(now - t0, a) for a in eng.poll(now)]
	return out


def main():
	args, lock_delay, dim_delay = sys.argv[1:], 10.0, 5.0
	while args and args[0].startswith("--"):
		if args[0] == "--lock-delay":
			lock_delay = float(args[1])
		elif args[0] == "--dim-delay":
			dim_delay = float(args[1])
		else:
			sys.exit(__doc__ or "bad option")
		args = args[2:]
	for base in args:
		base = base.removesuffix(".log")
		result = replay(base, lock_delay, dim_delay)
		if result is None:
			print(f"{os.path.basename(base)}: no raw reports")
		else:
			print(f"{os.path.basename(base)}: " + (" ".join(f"{a}@{t:.1f}s" for t, a in result) or "nothing"))


if __name__ == "__main__":
	main()
