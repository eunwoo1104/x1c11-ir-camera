#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Decode the raw report files written by tools/dev-presence-probe.sh.

    tools/dev-presence-decode.py build/presence-probe-<time> [sensor,sensor,...] [max_lines]

<time> is the log name without ".log". Sensors are the numbers N of
HID-SENSOR-2000e1.N.auto; default: every sensor that was recorded.

File format (hid_sensor_custom character device): a sequence of records
    u32 usage_id (0x2000e1), u64 timestamp (CLOCK_REALTIME, ns), u32 length, raw input report
Report: byte 0 sensor state, byte 1 event (6 = data pushed by the sensor,
5 = answer to a sysfs poll, payload all zero), bytes 2..25 three 8-byte
timestamps, bytes 26.. payload. Only event-6 reports are shown, and only when
the payload changes.
"""
import glob
import re
import struct
import sys
import time


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    base = sys.argv[1].removesuffix(".log")
    want = sys.argv[2].split(",") if len(sys.argv) > 2 and sys.argv[2] else None
    max_lines = int(sys.argv[3]) if len(sys.argv) > 3 else 40

    phases, names = {}, {}
    for line in open(base + ".log"):
        m = re.match(r"# sensor HID-SENSOR-2000e1\.(\d+)\.auto = (.*)", line)
        if m:
            names[m.group(1)] = m.group(2)
        if line.startswith("#"):
            continue
        stamp, phase = line.split()[:2]
        if phase not in phases:
            h, mnt, sec = stamp.split(":")
            phases[phase] = int(h) * 3600 + int(mnt) * 60 + float(sec)

    records = {}
    for path in glob.glob(base + ".HID-SENSOR-*.bin"):
        n = path.split(".")[-3]
        blob = open(path, "rb").read()
        off, out = 0, []
        while off + 16 <= len(blob):
            _usage, ts, length = struct.unpack_from("<IQI", blob, off)
            off += 16
            data = blob[off:off + length]
            off += length
            if len(data) == length:
                out.append((ts, data))
        records[n] = out
    if not any(records.values()):
        sys.exit("no raw reports found next to " + base + ".log")

    t0 = min(r[0][0] for r in records.values() if r)
    lt = time.localtime(t0 / 1e9)
    t0_day = lt.tm_hour * 3600 + lt.tm_min * 60 + lt.tm_sec + (t0 % 10**9) / 1e9
    print(f"{base}: second phase at {phases.get('away', 0) - t0_day:.1f}s, "
          f"third phase at {phases.get('back', 0) - t0_day:.1f}s")

    for n in want or sorted(records, key=int):
        allr = records.get(n, [])
        pushed = [(ts, d) for ts, d in allr if len(d) > 1 and d[1] == 6]
        print(f"== {n} {names.get(n, '?')}: {len(pushed)} pushed reports of {len(allr)}")
        prev, shown, changes = None, 0, 0
        for ts, d in pushed:
            payload = d[26:].rstrip(b"\0") if len(d) > 60 else d[26:]
            if payload == prev:
                continue
            prev = payload
            changes += 1
            if shown < max_lines:
                print(f"   {(ts - t0) / 1e9:6.1f}s  {payload.hex(' ')}")
                shown += 1
        if changes > shown:
            print(f"   ... {changes} payload changes in total")


if __name__ == "__main__":
    main()
