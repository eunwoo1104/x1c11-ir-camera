#!/bin/bash
# SPDX-License-Identifier: MIT
# Make the RGB webcam (OV2740 via Intel camera HAL + v4l2-relayd) output 1920x1080
# instead of Ubuntu's default 1280x720. Run with sudo. Unrelated to the IR camera.
#   sudo tools/rgb-fhd.sh          # set 1920x1080 (backup: default.conf.bak)
#   sudo tools/rgb-fhd.sh revert   # restore the backup
set -euo pipefail
conf=/etc/v4l2-relayd.d/default.conf
unit=v4l2-relayd@default.service
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
[ -f "$conf" ] || { echo "$conf not found: is the IPU6 camera stack (v4l2-relayd, Intel camera HAL) installed?" >&2; exit 1; }

case ${1:-set} in
set)
	grep -q '^VIDEOSRC=icamerasrc' "$conf" || { echo "$conf does not use icamerasrc; not touching it" >&2; exit 1; }
	[ -f "$conf.bak" ] || cp -p "$conf" "$conf.bak"
	sed -i 's/^WIDTH=.*/WIDTH=1920/; s/^HEIGHT=.*/HEIGHT=1080/' "$conf"
	;;
revert)
	[ -f "$conf.bak" ] || { echo "no backup at $conf.bak" >&2; exit 1; }
	cp -p "$conf.bak" "$conf"
	;;
*) echo "usage: $0 [set|revert]" >&2; exit 2 ;;
esac
systemctl restart "$unit"
sleep 2
grep -E '^(WIDTH|HEIGHT)=' "$conf" | tr '\n' ' '; echo
v4l2-ctl -d "/dev/$(grep -l -m1 -x "$(sed -n 's/^CARD_LABEL=//p' "$conf")" /sys/devices/virtual/video4linux/*/name | cut -d/ -f6)" --get-fmt-video 2>/dev/null | grep Width || true
