#!/bin/bash
# SPDX-License-Identifier: MIT
# Install / remove the x1c11-ir-camera DKMS package. Run with sudo.
#   sudo tools/dkms-install.sh install   # copy to /usr/src, build+install for every kernel with headers and a snapshot
#   sudo tools/dkms-install.sh remove    # remove from all kernels (stock modules come back after reboot)
#   tools/dkms-install.sh status
# Nothing changes in the running kernel until reboot.
set -euo pipefail
NAME=x1c11-ir-camera
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$(dirname "$0")/../dkms/dkms.conf")
SRC=/usr/src/$NAME-$VER
root=$(cd "$(dirname "$0")/.." && pwd)

need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }

case ${1:-status} in
install)
	need_root
	if dkms status "$NAME/$VER" | grep -q .; then
		echo "$NAME/$VER is already registered; run 'remove' first to reinstall" >&2; exit 1
	fi
	rm -rf "$SRC"
	mkdir -p "$SRC"
	cp -r "$root"/dkms/. "$SRC"/
	rm -rf "$SRC/work"
	dkms add "$NAME/$VER"
	for kdir in /lib/modules/*/build; do
		k=$(basename "$(dirname "$kdir")")
		if [ -d "$root/dkms/src/${k%-*}" ]; then
			dkms install "$NAME/$VER" -k "$k"
		else
			echo "skip $k: no source snapshot (stock modules stay)"
		fi
	done
	echo; echo "installed. Reboot to load the new modules."
	;;
remove)
	need_root
	dkms remove "$NAME/$VER" --all || true
	rm -rf "$SRC"
	echo "removed. Reboot to go back to the stock ipu-bridge / intel-ipu6-isys."
	;;
status)
	dkms status "$NAME"
	for m in ov9234 ipu-bridge intel-ipu6-isys; do
		printf '%-16s %s\n' "$m" "$(modinfo -F filename "$m" 2>/dev/null || echo '(none)')"
	done
	;;
*) echo "usage: $0 install|remove|status" >&2; exit 2 ;;
esac
