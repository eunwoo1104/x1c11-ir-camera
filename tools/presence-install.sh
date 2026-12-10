#!/bin/bash
# SPDX-License-Identifier: MIT
# Install / remove the presence auto-lock service. Run with sudo.
#   sudo tools/presence-install.sh install   # service + x1c11-presence command, started and enabled
#   tools/presence-install.sh extension      # GNOME quick-settings toggle, as your user (no sudo)
#   sudo tools/presence-install.sh remove     # service, command and saved switches
#   tools/presence-install.sh extension-remove
#   tools/presence-install.sh status
# Settings: PRESENCE_* in /etc/x1c11-ir.conf (see userspace/x1c11-ir.conf), then
#   sudo systemctl restart x1c11-presenced
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
U=$root/userspace
LIBEXEC=/usr/local/libexec/x1c11-ir
UUID=x1c11-presence@x1c11-ir-camera
EXT_DIR=${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$UUID
need_user() { [ "$(id -u)" != 0 ] || { echo "run this one as your own user, without sudo" >&2; exit 1; }; }
need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }

case ${1:-status} in
install)
	need_root
	if ! ls /dev/HID-SENSOR-2000e1.*.auto >/dev/null 2>&1; then
		echo "no ISH custom sensors (/dev/HID-SENSOR-2000e1.*): is hid_sensor_custom loaded?" >&2
		exit 1
	fi
	install -d -m755 $LIBEXEC
	install -m755 "$U"/x1c11-presenced $LIBEXEC/
	install -m755 "$U"/x1c11-presence /usr/local/bin/
	[ -f /etc/x1c11-ir.conf ] || install -m644 "$U"/x1c11-ir.conf /etc/x1c11-ir.conf
	install -m644 "$U"/x1c11-presenced.service /etc/systemd/system/
	systemctl daemon-reload
	systemctl enable x1c11-presenced.service
	systemctl restart x1c11-presenced.service
	sleep 2
	systemctl --no-pager --lines=5 status x1c11-presenced.service || true
	echo
	echo "installed. Try: x1c11-presence status     Log: journalctl -b -t x1c11-presenced -f"
	echo "Panel toggle (as your user): $0 extension"
	;;
remove)
	need_root
	systemctl disable --now x1c11-presenced.service 2>/dev/null || true
	rm -f /etc/systemd/system/x1c11-presenced.service $LIBEXEC/x1c11-presenced /usr/local/bin/x1c11-presence
	rm -f /var/lib/x1c11-ir/presence.json
	rmdir $LIBEXEC 2>/dev/null || true
	systemctl daemon-reload
	echo "removed (settings in /etc/x1c11-ir.conf are kept)."
	;;
extension)
	need_user
	install -d -m755 "$EXT_DIR"
	install -m644 "$root/gnome-extension/$UUID"/* "$EXT_DIR"/
	# A running GNOME Shell on Wayland only finds new extensions at the next login.
	if gnome-extensions enable "$UUID" 2>/dev/null; then
		echo "panel toggle installed and enabled (quick settings: Presence)."
	else
		echo "panel toggle installed. Log out and in once, then run: gnome-extensions enable $UUID"
	fi
	;;
extension-remove)
	need_user
	gnome-extensions disable "$UUID" 2>/dev/null || true
	rm -rf "$EXT_DIR"
	echo "panel toggle removed."
	;;
status)
	systemctl is-enabled x1c11-presenced.service 2>/dev/null | sed 's/^/service enabled: /' || echo "service: not installed"
	systemctl is-active x1c11-presenced.service 2>/dev/null | sed 's/^/service active:  /' || true
	[ -d "$EXT_DIR" ] && echo "panel toggle: installed" || echo "panel toggle: not installed"
	;;
*) echo "usage: $0 install|extension|remove|extension-remove|status" >&2; exit 2 ;;
esac
