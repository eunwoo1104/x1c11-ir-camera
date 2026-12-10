#!/bin/bash
# SPDX-License-Identifier: MIT
# Install / remove the IR face authentication userspace. Run with sudo.
#   sudo tools/face-install.sh install   # files + service (PAM not touched)
#   sudo tools/face-install.sh pam-on    # add face login to common-auth (sudo, login, lock screen, polkit…)
#   sudo tools/face-install.sh pam-off   # take it out of common-auth again
#   sudo tools/face-install.sh remove [--purge]   # everything; --purge also deletes enrolled faces
#   tools/face-install.sh status
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
U=$root/userspace
LIB=/usr/local/lib/x1c11-ir
LIBEXEC=/usr/local/libexec/x1c11-ir
SHARE=/usr/local/share/x1c11-ir
need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }

case ${1:-status} in
install)
	need_root
	missing=
	python3 -c 'import cv2, numpy' 2>/dev/null || missing="python3-opencv python3-numpy"
	for b in media-ctl v4l2-ctl; do command -v $b >/dev/null || missing="$missing v4l-utils"; done
	[ -z "$missing" ] || { echo "install first: sudo apt install $missing" >&2; exit 1; }
	python3 -c 'import cv2; assert hasattr(cv2, "FaceRecognizerSF")' || { echo "OpenCV without FaceRecognizerSF" >&2; exit 1; }
	(cd "$root/models" && sha256sum -c --quiet SHA256SUMS) || { echo "models missing or corrupt: run tools/fetch-models.sh (as your user) first" >&2; exit 1; }
	[ -e /sys/bus/i2c/devices/i2c-OVTI9234:00/driver ] || echo "warning: ov9234 not bound (DKMS package / reboot?)"

	install -d -m755 $LIB $LIBEXEC $SHARE/models
	install -m644 "$U"/irface.py "$U"/irled.py $LIB/
	install -m755 "$U"/x1c11-face-authd "$U"/x1c11-ir-led $LIBEXEC/
	install -m755 "$U"/x1c11-face /usr/local/bin/
	install -m644 "$root"/models/*.onnx "$root"/models/SHA256SUMS "$root"/models/README.md $SHARE/models/
	[ -f /etc/x1c11-ir.conf ] || install -m644 "$U"/x1c11-ir.conf /etc/x1c11-ir.conf
	install -m644 "$U"/modules-load-x1c11-ir.conf /etc/modules-load.d/x1c11-ir.conf
	install -m644 "$U"/x1c11-face-authd.service /etc/systemd/system/
	install -m644 "$U"/pam-config-x1c11-face /usr/share/pam-configs/x1c11-face
	modprobe i2c-dev
	systemctl daemon-reload
	systemctl enable x1c11-face-authd.service
	systemctl restart x1c11-face-authd.service
	sleep 2
	systemctl --no-pager --lines=5 status x1c11-face-authd.service || true
	echo
	echo "installed. Next: sudo x1c11-face enroll   then   x1c11-face test   then   sudo $0 pam-on"
	;;
pam-on)
	need_root
	pam-auth-update --enable x1c11-face
	grep -n "x1c11-face\|pam_fprintd\|pam_unix" /etc/pam.d/common-auth
	;;
pam-off)
	need_root
	pam-auth-update --disable x1c11-face
	grep -n "x1c11-face\|pam_fprintd\|pam_unix" /etc/pam.d/common-auth
	;;
remove)
	need_root
	[ -f /usr/share/pam-configs/x1c11-face ] && pam-auth-update --remove x1c11-face || true
	rm -f /usr/share/pam-configs/x1c11-face
	systemctl disable --now x1c11-face-authd.service 2>/dev/null || true
	rm -f /etc/systemd/system/x1c11-face-authd.service /etc/modules-load.d/x1c11-ir.conf /usr/local/bin/x1c11-face
	rm -f $LIBEXEC/x1c11-face-authd $LIBEXEC/x1c11-ir-led
	rmdir $LIBEXEC 2>/dev/null || true   # kept if x1c11-presenced is installed
	rm -rf $LIB $SHARE
	systemctl daemon-reload
	if [ "${2:-}" = --purge ]; then rm -rf /var/lib/x1c11-ir /etc/x1c11-ir.conf; echo "purged enrolled faces and config"; fi
	echo "removed."
	;;
status)
	systemctl is-enabled x1c11-face-authd.service 2>/dev/null | sed 's/^/service enabled: /' || echo "service: not installed"
	systemctl is-active x1c11-face-authd.service 2>/dev/null | sed 's/^/service active:  /' || true
	grep -q x1c11-face /etc/pam.d/common-auth 2>/dev/null && echo "PAM: on (common-auth)" || echo "PAM: off"
	;;
*) echo "usage: $0 install|pam-on|pam-off|remove [--purge]|status" >&2; exit 2 ;;
esac
