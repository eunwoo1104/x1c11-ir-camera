#!/bin/bash
# SPDX-License-Identifier: MIT
# Build-only check for one kernel, no root, nothing installed.
#  1. Pristine snapshot -> built ipu-bridge / intel-ipu6-isys must have the same
#     srcversion as the kernel's stock modules (proves the snapshot matches).
#  2. Patched build -> all three modules must build; shows what changed.
#
# usage: tools/verify-build.sh [kernelver]   (default: running kernel)
# For a kernel that is not installed (tools/kernel-upgrade.sh check), point X1C11_KDIR at
# its unpacked headers and X1C11_MODDIR at a directory holding its stock modules.
set -euo pipefail
kver=${1:-$(uname -r)}
root=$(cd "$(dirname "$0")/.." && pwd)
kdir=${X1C11_KDIR:-/lib/modules/$kver/build}
moddir=${X1C11_MODDIR:-/lib/modules/$kver}
[ -d "$kdir" ] || { echo "no headers for $kver ($kdir)" >&2; exit 1; }

out=$root/build/$kver
rm -rf "$out"; mkdir -p "$out"

build() {  # $1 = dir, $2 = extra prepare flag
	cp -r "$root/dkms" "$1"
	"$1/prepare.sh" "$kver" ${2:-} >/dev/null
	make -s -C "$kdir" M="$1" modules >"$1.log" 2>&1 || { tail -30 "$1.log"; return 1; }
}
srcver() { modinfo -F srcversion "$1"; }
# Always the kernel's own module. While this package is installed, DKMS moves the
# originals out of kernel/ into /var/lib/dkms/<pkg>/original_module/.
stock() {
	{ find "$moddir/kernel" -name "$1.ko*"
	  # absent until DKMS has installed for this kernel; must not fail the pipeline
	  find /var/lib/dkms/x1c11-ir-camera/original_module/"$kver" -name "$1.ko*" ! -name '*.origin' 2>/dev/null || true
	} | head -1
}

status=0
echo "== $kver: pristine snapshot vs stock modules"
build "$out/pristine" --pristine
for m in ipu-bridge:work/ipu-bridge.ko intel-ipu6-isys:work/ipu6/intel-ipu6-isys.ko; do
	name=${m%%:*}; ko=$out/pristine/${m#*:}
	s=$(stock "$name")
	case $s in */updates/*) echo "  note: $name resolves to $s (already overridden)";; esac
	a=$(srcver "$ko"); b=$(srcver "$s")
	if [ "$a" = "$b" ]; then echo "  OK    $name  srcversion $a"
	else echo "  DIFF  $name  built=$a stock=$b"; status=1; fi
done

echo "== $kver: patched build"
build "$out/patched"
for ko in ov9234.ko work/ipu-bridge.ko work/ipu6/intel-ipu6-isys.ko; do
	f=$out/patched/$ko
	echo "  built $(basename "$ko")  vermagic: $(modinfo -F vermagic "$f" | cut -d' ' -f1)"
done
modinfo -F alias "$out/patched/ov9234.ko" | sed 's/^/  ov9234 alias: /'
echo "== patch effect"
diff -ru "$out/pristine/work" "$out/patched/work" -x '*.o' -x '*.ko' -x '*.mod*' -x '.*' -x 'Module.symvers' -x 'modules.order' \
	| grep -E '^[+-][^+-]' | sed 's/^/  /' || true
exit $status
