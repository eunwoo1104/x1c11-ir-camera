#!/bin/bash
# SPDX-License-Identifier: MIT
# Install / remove the x1c11-ir-camera DKMS package. Run with sudo.
#   sudo tools/dkms-install.sh install [--hold-kernel|--no-hold-kernel]
#                                        # copy to /usr/src, build+install for every kernel with headers and a snapshot;
#                                        # asks whether apt may install new kernels on its own (see tools/kernel-upgrade.sh)
#   sudo tools/dkms-install.sh reinstall # remove + install after the sources changed; keeps the kernel guard as it is
#   sudo tools/dkms-install.sh remove    # remove from all kernels (stock modules come back after reboot), release the kernel guard
#   tools/dkms-install.sh status
# Nothing changes in the running kernel until reboot.
set -euo pipefail
NAME=x1c11-ir-camera
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$(dirname "$0")/../dkms/dkms.conf")
SRC=/usr/src/$NAME-$VER
root=$(cd "$(dirname "$0")/.." && pwd)
guard=$root/tools/kernel-upgrade.sh

need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }
guard_state() { "$guard" guard status 2>/dev/null | sed -n 's/^guard: //p'; }

# Every registered version, not only the repository's: an older one left behind keeps
# being built for new kernels and fails there.
remove_all() {
	local v
	for v in $(dkms status "$NAME" | sed -n "s|^$NAME/\([^,:]*\)[,:].*|\1|p" | sort -u); do
		dkms remove "$NAME/$v" --all || true
		rm -rf "/usr/src/$NAME-$v"
	done
	rm -rf "$SRC"
}

install() {
	local kdir k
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
}

# Without the guard a new kernel is installed by apt as usual; if the package has no
# snapshot for it yet, DKMS skips it and that kernel runs without the IR camera.
ask_guard() {  # $1 = yes | no | ask
	local answer=$1 reply
	if [ "$(guard_state)" = on ]; then
		echo "kernel guard is on: new kernels are installed with 'sudo tools/kernel-upgrade.sh install' only"
		return
	fi
	if [ "$answer" = ask ]; then
		answer=no
		if [ -t 0 ]; then
			echo "apt can install new kernels on its own; the IR camera then stops working on a kernel"
			echo "this package has no source snapshot for, until 'sudo tools/kernel-upgrade.sh install' is run."
			read -r -p "Hold kernel upgrades until the modules are verified for the new kernel? [y/N] " reply
			case $reply in [yY]*) answer=yes ;; esac
		fi
	fi
	if [ "$answer" = yes ]; then
		"$guard" guard on
	else
		echo "kernel guard is off (turn it on later with: sudo tools/kernel-upgrade.sh guard on)"
	fi
}

case ${1:-status} in
install)
	need_root
	hold=ask
	case ${2:-} in
	--hold-kernel) hold=yes ;;
	--no-hold-kernel) hold=no ;;
	"") ;;
	*) echo "usage: $0 install [--hold-kernel|--no-hold-kernel]" >&2; exit 2 ;;
	esac
	if dkms status "$NAME/$VER" | grep -q .; then
		echo "$NAME/$VER is already registered; use 'reinstall'" >&2; exit 1
	fi
	remove_all
	install
	echo
	ask_guard "$hold"
	echo; echo "installed. Reboot to load the new modules."
	;;
reinstall)
	need_root
	remove_all
	install
	echo; echo "kernel guard: $(guard_state)"
	echo "installed. Reboot to load the new modules."
	;;
remove)
	need_root
	remove_all
	if [ "$(guard_state)" != off ]; then
		"$guard" guard off >/dev/null
		echo "kernel guard released: apt installs new kernels again"
	fi
	echo "removed. Reboot to go back to the stock ipu-bridge / intel-ipu6-isys."
	;;
status)
	dkms status "$NAME"
	for m in ov9234 ipu-bridge intel-ipu6-isys; do
		printf '%-16s %s\n' "$m" "$(modinfo -F filename "$m" 2>/dev/null || echo '(none)')"
	done
	echo "kernel guard: $(guard_state)"
	;;
*) echo "usage: $0 install|reinstall|remove|status" >&2; exit 2 ;;
esac
