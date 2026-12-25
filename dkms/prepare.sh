#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# DKMS PRE_BUILD hook: prepare work/ from the pristine Ubuntu source snapshot that
# matches the target kernel, then apply the patches in patches/.
#
# usage: prepare.sh <kernelver> [--pristine]
#   <kernelver>  e.g. 7.0.0-48-generic (flavour suffix is stripped)
#   --pristine   copy the snapshot without patches (used to prove that the
#                snapshot is byte-identical to the running kernel's modules)
#
# If there is no snapshot for the kernel, the build fails on purpose: building
# IPU6 modules from a source tree that does not match the kernel could break the
# RGB webcam. That kernel then keeps its stock modules (no IR camera). Under DKMS
# this is not reached: dkms.conf makes DKMS skip such a kernel before PRE_BUILD.
set -eu
cd "$(dirname "$0")"

kver=${1:?usage: prepare.sh <kernelver> [--pristine]}
base=${kver%-*}            # 7.0.0-48-generic -> 7.0.0-48
src=src/$base

if [ ! -d "$src" ]; then
	echo "x1c11-ir-camera: no Ubuntu source snapshot for $kver (looked for $src)." >&2
	echo "x1c11-ir-camera: add one with tools/import-ubuntu-src.sh $base and reinstall." >&2
	exit 1
fi

rm -rf work
cp -r "$src" work
cp kbuild/Makefile.work work/Makefile
cp kbuild/Makefile.ipu6 work/ipu6/Makefile

if [ "${2:-}" != "--pristine" ]; then
	for p in patches/*.patch; do
		# patch paths are a/drivers/media/pci/intel/...; work/ mirrors .../intel/
		if patch -d work -p5 -R --dry-run --fuzz=0 --force --quiet < "$p" >/dev/null 2>&1; then
			# The patch was merged into this kernel's source: nothing to do. The
			# rebuilt module is then identical to stock, and ov9234 still builds.
			echo "x1c11-ir-camera: $(basename "$p") already in $src, skipped"
		elif ! patch -d work -p5 --forward --fuzz=0 --quiet < "$p"; then
			echo "x1c11-ir-camera: $(basename "$p") does not apply to $src." >&2
			echo "x1c11-ir-camera: the kernel may carry a different fix; check the upstream source and update patches/." >&2
			exit 1
		fi
	done
fi
echo "x1c11-ir-camera: prepared work/ from $src${2:+ ($2)}"
