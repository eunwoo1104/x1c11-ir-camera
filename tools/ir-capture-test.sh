#!/bin/bash
# SPDX-License-Identifier: MIT
# Capture a short raw clip from the OV9234 IR sensor. Run with sudo.
#   sudo tools/ir-capture-test.sh          # sensor only, illuminator off
#   sudo tools/ir-capture-test.sh --led    # with the LM3643 IR illuminator (torch, ~3 s max)
# Output: captures/<time>/ (raw + a few PGM frames + stats), owned by the invoking user.
# The IR link is disabled again at the end so the RGB camera HAL is not disturbed.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
LED=no; [ "${1:-}" = --led ] && LED=yes

CSI="Intel IPU6 CSI2 0"
CAP="Intel IPU6 ISYS Capture 0"
FMT="Y10_1X10/644x364"
W=644; H=364; FRAMES=45     # 1.5 s at 30 fps

suffix=; if [ $LED = yes ]; then suffix=-led; fi
out=$root/captures/$(date +%Y%m%d-%H%M%S)$suffix
mkdir -p "$out"

led() {  # LM3643 at 0x63 on the INT347D bus; values from ipu6-ir-face userspace/cloc-ir-led
	local bus; bus=$(basename "$(readlink -f /sys/bus/i2c/devices/i2c-INT347D:00/..)")
	modprobe i2c-dev
	[ "$(i2cget -y -f "${bus#i2c-}" 0x63 0x0c)" = 0x02 ] || { echo "LM3643 not found on $bus" >&2; return 1; }
	case $1 in
	on)  i2cset -y -f "${bus#i2c-}" 0x63 0x05 0xbf; i2cset -y -f "${bus#i2c-}" 0x63 0x06 0xbf
	     i2cset -y -f "${bus#i2c-}" 0x63 0x01 0x8b ;;   # torch, both LEDs, code 0x3F (~89 mA)
	off) i2cset -y -f "${bus#i2c-}" 0x63 0x01 0x80 ;;   # standby
	esac
}
cleanup() {
	if [ $LED = yes ]; then led off || true; fi
	media-ctl -l "\"$CSI\":1 -> \"$CAP\":0 [0]" 2>/dev/null || true
	chown -R "${SUDO_UID:-0}:${SUDO_GID:-0}" "$out" 2>/dev/null || true
}
trap cleanup EXIT

[ -e /sys/bus/i2c/devices/i2c-OVTI9234:00/driver ] || { echo "ov9234 is not bound" >&2; exit 1; }
[ $LED = yes ] && ! command -v i2cset >/dev/null && { echo "install i2c-tools for --led" >&2; exit 1; }

sensor=$(media-ctl -p | grep -oE 'ov9234 [0-9]+-0036' | head -1)
node=$(media-ctl -e "$CAP")
media-ctl -l "\"$CSI\":1 -> \"$CAP\":0 [1]"
media-ctl -V "\"$sensor\":0 [fmt:$FMT field:none]"
media-ctl -V "\"$CSI\":0/0 [fmt:$FMT field:none]"
v4l2-ctl -d "$node" --set-fmt-video=width=$W,height=$H,pixelformat='Y10 '
bpl=$(v4l2-ctl -d "$node" --get-fmt-video | awk -F: '/Bytes per Line/{gsub(/ /,"",$2); print $2}')
echo "sensor: $sensor  capture node: $node  bytesperline: $bpl  led: $LED"

if [ $LED = yes ]; then led on; fi
start=$(date +%s.%N)
timeout 10 v4l2-ctl -d "$node" --stream-mmap=4 --stream-count=$FRAMES --stream-to="$out/ir.y10" 2>"$out/v4l2.log" || echo "v4l2-ctl exit $? (see v4l2.log)"
end=$(date +%s.%N)
if [ $LED = yes ]; then led off; fi

echo "captured $(stat -c %s "$out/ir.y10" 2>/dev/null || echo 0) bytes in $(echo "$end - $start" | bc) s"
python3 -I "$root/tools/y10-to-pgm.py" "$out/ir.y10" $W $H "$bpl" "$out/frame" 10 | tee "$out/stats.txt"
journalctl -k --since "@${start%.*}" --no-pager -q | grep -iE "ipu6|ov9234|isys" > "$out/kernel.log" || true
if [ -s "$out/kernel.log" ]; then echo "kernel messages:"; sed "s/^/  /" "$out/kernel.log"; fi
echo "output: $out"
