#!/bin/bash
# SPDX-License-Identifier: MIT
# Kernel upgrades that cannot take the IR camera away: a new kernel is installed only
# after the DKMS modules were verified against it.
#   tools/kernel-upgrade.sh check [abi]            no root: verify the newest kernel in apt (or <abi>, e.g. 7.0.0-56)
#   sudo tools/kernel-upgrade.sh install           check again, then install that kernel together with the modules
#   sudo tools/kernel-upgrade.sh guard on|off      hold / release the kernel metapackages (apt then skips new kernels)
#   tools/kernel-upgrade.sh guard                  show the guard state
#   tools/kernel-upgrade.sh notify on|off|status   daily check with a desktop notification (as your user, no sudo)
# Exit status of check: 0 verified and `install` has work to do, 1 verification failed,
# 2 could not check (no network, package lists out of date), 3 nothing to do.
set -euo pipefail
NAME=x1c11-ir-camera
root=$(cd "$(dirname "$0")/.." && pwd)
self=$root/tools/kernel-upgrade.sh
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$root/dkms/dkms.conf")
flavor=$(uname -r); flavor=${flavor##*-}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/$NAME/kernel
state=${XDG_STATE_HOME:-$HOME/.local/state}/$NAME
unitdir=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
unit=x1c11-kernel-check

die() { echo "$*" >&2; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "run with sudo"; }

# Installed metapackages of this flavour (linux-generic-hwe-26.04, linux-modules-ipu6-generic-hwe-26.04, …).
# They are what pulls in each new kernel ABI, so they are what gets held.
METAS=()
while read -r p; do METAS+=("$p"); done < <(
	dpkg-query -W -f='${db:Status-Abbrev}${Package}\n' 'linux-*' 2>/dev/null \
	| sed -n -E "s/^[ih]i (linux-(image-|headers-|modules-[a-z0-9]+-)?${flavor}(-hwe-[0-9.]+)?)\$/\1/p")

# ABI (7.0.0-56) of the kernel the image metapackage would install next.
candidate_abi() {
	local img="" m cand dep
	for m in "${METAS[@]}"; do
		case $m in linux-image-"$flavor"*) img=$m ;; esac
	done
	[ -n "$img" ] || { echo "no linux-image-$flavor metapackage is installed" >&2; return 1; }
	cand=$(apt-cache policy "$img" | sed -n 's/^ *Candidate: //p')
	dep=$(apt-cache show "$img=$cand" 2>/dev/null | sed -n -E "s/^Depends:.*linux-image-([0-9.]+-[0-9]+)-$flavor.*/\1/p")
	dep=${dep%%$'\n'*}
	[ -n "$dep" ] || { echo "cannot tell which kernel $img $cand installs" >&2; return 1; }
	echo "$dep"
}
kernel_installed() { [ "$(dpkg-query -W -f='${db:Status-Status}' "linux-image-$1" 2>/dev/null)" = installed ]; }
dkms_installed() { dkms status "$NAME" 2>/dev/null | grep -q "^$NAME/[^,]*, $1, .*: installed"; }
held() { apt-mark showhold | grep -Fx -f <(printf '%s\n' "${METAS[@]}") || true; }

# Run as the user behind sudo: downloads and builds do not need root, and the files
# they leave in the repository should not belong to root.
as_user() {
	if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
		runuser -u "$SUDO_USER" -- env HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)" "$@"
	else
		"$@"
	fi
}

# Download the kernel's packages without installing them and unpack what a build needs:
# installing even the headers alone would already trigger the DKMS build.
unpack_kernel() {  # $1 = abi; sets kdir and moddir
	local abi=$1 k=$1-$flavor d=$cache/$1 p f
	mkdir -p "$cache"
	find "$cache" -mindepth 1 -maxdepth 1 ! -name "$abi" -exec rm -rf {} +
	rm -rf "$d/root"; mkdir -p "$d/deb" "$d/root"
	for p in "linux-headers-$abi" "linux-headers-$k" "linux-modules-$k"; do
		f=$(find "$d/deb" -name "${p}_*.deb")
		if [ -z "$f" ] || ! dpkg-deb --info "$f" >/dev/null 2>&1; then
			rm -f "$d/deb/${p}"_*.deb
			(cd "$d/deb" && apt-get download -q "$p") || return 2
		fi
	done
	for p in "linux-headers-$abi" "linux-headers-$k"; do
		dpkg-deb -x "$d/deb/${p}"_*.deb "$d/root"
	done
	dpkg-deb --fsys-tarfile "$d/deb/linux-modules-$k"_*.deb \
		| tar -x -C "$d/root" --wildcards '*/ipu-bridge.ko*' '*/intel-ipu6-isys.ko*'
	kdir=$d/root/usr/src/linux-headers-$k
	moddir=$d/root/usr/lib/modules/$k
}

cmd_check() {
	local abi=${1:-} k out rc=0 kdir="" moddir="" why
	if [ -z "$abi" ]; then
		abi=$(candidate_abi) || return 2
		k=$abi-$flavor
		if kernel_installed "$k" && dkms_installed "$k"; then
			echo "result: current $k is installed with the IR camera modules"
			return 3
		fi
	fi
	abi=${abi%-"$flavor"}; k=$abi-$flavor
	if ! kernel_installed "$k"; then
		echo "== $k is not installed"
	elif dkms_installed "$k"; then
		echo "== $k is installed with the IR camera modules"
	else
		echo "== $k is installed without the IR camera modules"
	fi
	if [ ! -d "$root/dkms/src/$abi" ]; then
		"$root/tools/import-ubuntu-src.sh" "$abi" || { echo "result: unknown $k no source snapshot could be fetched"; return 2; }
	fi
	if [ ! -e "/lib/modules/$k/build/Makefile" ]; then
		unpack_kernel "$abi" || { echo "result: unknown $k its packages could not be downloaded"; return 2; }
	fi
	out=$(X1C11_KDIR=$kdir X1C11_MODDIR=$moddir "$root/tools/verify-build.sh" "$k" 2>&1) || rc=$?
	rm -rf "$cache/$abi/root"
	if [ $rc = 0 ]; then
		echo "$out" | grep -E '^==|^  (OK|built)' || true
		echo "result: pass $k snapshot matches the stock modules, patches apply, modules build"
		return 0
	fi
	echo "$out"
	case $out in
	*"does not apply"*) why="a patch in dkms/patches/ does not apply to this kernel" ;;
	*"  DIFF  "*) why="the source snapshot does not match this kernel's stock modules" ;;
	*) why="the modules do not build" ;;
	esac
	echo "result: fail $k $why"
	return 1
}

cmd_install() {
	need_root
	local rc=0 abi k h
	dkms status "$NAME/$VER" 2>/dev/null | grep -q . \
		|| die "$NAME/$VER is not registered with DKMS; run: sudo tools/dkms-install.sh reinstall"
	as_user "$self" check || rc=$?
	[ $rc != 3 ] || exit 0
	[ $rc = 0 ] || die "not installing a kernel that was not verified"
	abi=$(candidate_abi); k=$abi-$flavor

	# The kernel's postinst builds from the registered copy, which needs the snapshot too.
	rm -rf "/usr/src/$NAME-$VER/src/$abi"
	cp -r "$root/dkms/src/$abi" "/usr/src/$NAME-$VER/src/$abi"

	h=$(held)
	if [ -n "$h" ]; then
		# shellcheck disable=SC2086
		apt-mark unhold $h >/dev/null
		# shellcheck disable=SC2064,SC2086
		trap "apt-mark hold $(echo $h) >/dev/null; echo 'kernel guard is on again'" EXIT
	fi
	apt-get install "${METAS[@]}"
	kernel_installed "$k" || die "$k was not installed"
	dkms_installed "$k" || dkms install "$NAME/$VER" -k "$k"
	dkms_installed "$k" || die "the modules are not installed for $k (see: dkms status); the IR camera will not work on it"
	echo
	echo "installed $k with the IR camera modules. Reboot, then run tools/post-reboot-check.sh"
}

cmd_guard() {
	[ ${#METAS[@]} -gt 0 ] || die "no kernel metapackages of flavour '$flavor' are installed"
	local h n=0 m
	case ${1:-status} in
	on)  need_root; apt-mark hold "${METAS[@]}" >/dev/null; cmd_guard status ;;
	off) need_root; apt-mark unhold "${METAS[@]}" >/dev/null; cmd_guard status ;;
	status)
		h=$(held)
		for m in "${METAS[@]}"; do
			if grep -Fxq "$m" <<<"$h"; then n=$((n + 1)); printf '  %-44s held\n' "$m"
			else printf '  %-44s not held\n' "$m"; fi
		done
		if [ $n = ${#METAS[@]} ]; then echo "guard: on"
		elif [ $n = 0 ]; then echo "guard: off"
		else echo "guard: partial"; fi
		;;
	*) die "usage: $0 guard [on|off|status]" ;;
	esac
}

cmd_notify() {
	case ${1:-status} in
	on)
		[ "$(id -u)" != 0 ] || die "run as your user, without sudo"
		mkdir -p "$unitdir"
		cat >"$unitdir/$unit.service" <<-EOF
			[Unit]
			Description=Check whether a new kernel keeps the X1 Carbon IR camera modules

			[Service]
			Type=oneshot
			Nice=10
			ExecStart="$self" notify-run
		EOF
		cat >"$unitdir/$unit.timer" <<-EOF
			[Unit]
			Description=Daily kernel check for the X1 Carbon IR camera modules

			[Timer]
			OnStartupSec=5min
			OnUnitActiveSec=1d

			[Install]
			WantedBy=timers.target
		EOF
		systemctl --user daemon-reload
		systemctl --user enable --now "$unit.timer"
		;;
	off)
		[ "$(id -u)" != 0 ] || die "run as your user, without sudo"
		systemctl --user disable --now "$unit.timer" 2>/dev/null || true
		rm -f "$unitdir/$unit.service" "$unitdir/$unit.timer"
		systemctl --user daemon-reload
		;;
	status)
		if systemctl --user is-enabled --quiet "$unit.timer" 2>/dev/null; then echo "notify: on"; else echo "notify: off"; fi
		;;
	*) die "usage: $0 notify [on|off|status]" ;;
	esac
}

# Called by the timer. A verified kernel is announced every day until it is installed
# (the notification list is emptied by a reboot); a failed one only once per kernel.
cmd_notify_run() {
	local out rc=0 k
	out=$("$self" check 2>&1) || rc=$?
	echo "$out"
	k=$(sed -n 's/^result: [a-z]* \([^ ]*\) .*/\1/p' <<<"$out")
	mkdir -p "$state"
	case $rc in
	0)
		if kernel_installed "$k"; then
			notify-send -a "$NAME" -i camera-web "Kernel $k has no IR camera modules" \
				"They were verified for it. Run: sudo $self install"
		else
			notify-send -a "$NAME" -i software-update-available "Kernel $k can be installed" \
				"IR camera modules verified. Run: sudo $self install"
		fi
		;;
	1)
		if [ "$(cat "$state/kernel-failed" 2>/dev/null)" != "$k" ]; then
			notify-send -a "$NAME" -i dialog-warning "IR camera modules fail on kernel $k" \
				"$(sed -n 's/^result: fail [^ ]* //p' <<<"$out"). Details: $self check"
			echo "$k" >"$state/kernel-failed"
		fi
		;;
	esac
}

case ${1:-} in
check)      shift; cmd_check "$@" ;;
install)    cmd_install ;;
guard)      shift; cmd_guard "$@" ;;
notify)     shift; cmd_notify "$@" ;;
notify-run) cmd_notify_run ;;
*) sed -n '3,11p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
