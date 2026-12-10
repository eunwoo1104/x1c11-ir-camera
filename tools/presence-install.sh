#!/bin/bash
# SPDX-License-Identifier: MIT
# Install / remove the presence auto-lock service. Run with sudo.
#   sudo tools/presence-install.sh install   # service + x1c11-presence command, started and enabled
#   tools/presence-install.sh extension      # GNOME quick-settings toggle, as your user (no sudo)
#   sudo tools/presence-install.sh remove [--purge]   # service, command, saved switches; --purge also the settings
#   tools/presence-install.sh extension-remove
#   tools/presence-install.sh status
# Independent of the face-login install: own settings (/etc/x1c11-presence.conf), own state
# (/var/lib/x1c11-presence), own directory for the daemon. After changing settings:
#   sudo systemctl restart x1c11-presenced
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
U=$root/userspace
LIBEXEC=/usr/local/libexec/x1c11-presence
STATE=/var/lib/x1c11-presence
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
	# The sensors come from the vision chip of the "computer vision" camera option only.
	if ! python3 -I -c '
import importlib.machinery, importlib.util, sys
l = importlib.machinery.SourceFileLoader("presenced", sys.argv[1])
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("presenced", l))
l.exec_module(m)
sys.exit(0 if m.find_sensor(m.LEAVE_NAME) and m.find_sensor(m.AVAIL_NAME) else 1)' "$U"/x1c11-presenced; then
		echo "the vision chip sensors (\"Lenovo leave sense\", \"Lenovo availability\") were not found:" >&2
		echo "this machine does not seem to have the computer-vision camera option. Nothing installed." >&2
		exit 1
	fi
	install -d -m755 $LIBEXEC
	install -m755 "$U"/x1c11-presenced $LIBEXEC/
	install -m755 "$U"/x1c11-presence /usr/local/bin/
	[ -f /etc/x1c11-presence.conf ] || install -m644 "$U"/x1c11-presence.conf /etc/x1c11-presence.conf
	# Earlier versions shared directories with the face-login service: move over what was ours.
	if [ -f /var/lib/x1c11-ir/presence.json ]; then
		install -d -m700 $STATE
		mv /var/lib/x1c11-ir/presence.json $STATE/state.json
	fi
	rm -f /usr/local/libexec/x1c11-ir/x1c11-presenced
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
	rm -rf $LIBEXEC $STATE
	systemctl daemon-reload
	if [ "${2:-}" = --purge ]; then rm -f /etc/x1c11-presence.conf; echo "purged settings"; fi
	echo "removed."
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
*) echo "usage: $0 install|extension|remove [--purge]|extension-remove|status" >&2; exit 2 ;;
esac
