#!/bin/bash
# SPDX-License-Identifier: MIT
# After installing the DKMS package and rebooting: read-only checks, no root.
echo "== kernel: $(uname -r)"
echo "== IPU6"
if [ -e /dev/media0 ]; then echo "  /dev/media0 present (IPU6 probed)"; else echo "  /dev/media0 MISSING (IPU6 did not probe)"; fi
switch=$(journalctl -b --no-pager -q -o short-monotonic | grep -m1 "Switching root" | grep -oE '^\[ *[0-9.]+' | tr -d '[ ')
probe=$(journalctl -k -b --no-pager -q -o short-monotonic | grep -m1 "intel-ipu6 .*enabling device" | grep -oE '^\[ *[0-9.]+' | tr -d '[ ')
[ -n "$probe" ] && echo "  intel-ipu6 probe at ${probe}s, root switch at ${switch:-?}s$(awk -v p="$probe" -v s="$switch" 'BEGIN{if (s!="" && p<s) print "  <- probed inside initramfs"}')"
echo "== loaded modules"
for m in intel_ipu6 intel_ipu6_isys intel_ipu6_psys ipu_bridge ov2740 ov9234; do
	f=$(modinfo -F filename "$m" 2>/dev/null)
	printf '  %-16s %-8s %s\n' "$m" "$(lsmod | grep -q "^$m " && echo loaded || echo MISSING)" "$f"
done
echo "== sensor binding"
for s in INT3474:01 OVTI9234:00; do
	d=/sys/bus/i2c/devices/i2c-$s/driver
	[ -e "$d" ] && echo "  $s -> $(basename "$(readlink "$d")")" || echo "  $s NOT bound"
done
echo "== kernel log"
journalctl -k -b --no-pager | grep -iE "intel-ipu6.*(firmware|failed|Connected|Found supported)|ov9234|ov2740.*(fail|waiting|pending)" | sed 's/^/  /'
echo "== media graph (sensors)"
media-ctl -p -d /dev/media0 2>/dev/null | grep -E "entity.*(ov|OV)" | sed 's/^/  /'
echo "== RGB webcam (loopback format only; does not prove frames arrive)"
systemctl is-active v4l2-relayd@default.service | sed 's/^/  relayd: /'
# The loopback is found by its label: it is /dev/video0 only if v4l2loopback loaded first.
cam=$(grep -l -m1 -x "Intel MIPI Camera" /sys/devices/virtual/video4linux/*/name 2>/dev/null | cut -d/ -f6)
if [ -n "$cam" ]; then
	echo "  loopback: /dev/$cam"
	v4l2-ctl -d "/dev/$cam" --get-fmt-video 2>/dev/null | grep Width | sed 's/^/ /'
else
	echo "  loopback: no \"Intel MIPI Camera\" device (camera HAL / v4l2-relayd not set up, see README step 0)"
fi
