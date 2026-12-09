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
# RGB webcam. That kernel then keeps its stock modules (no IR camera).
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
		patch -d work -p5 --forward --quiet < "$p"
	done
fi
echo "x1c11-ir-camera: prepared work/ from $src${2:+ ($2)}"
