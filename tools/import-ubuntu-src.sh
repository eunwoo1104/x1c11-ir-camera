#!/bin/bash
# SPDX-License-Identifier: MIT
# Add a pristine Ubuntu source snapshot for a kernel ABI to dkms/src/<abi>/.
# Run this (no root needed) when a new Ubuntu kernel arrives, then rebuild the
# DKMS package. Sources come from the official linux-source-X.Y.Z package.
#
# usage: tools/import-ubuntu-src.sh 7.0.0-50
set -euo pipefail
abi=${1:?usage: import-ubuntu-src.sh <abi, e.g. 7.0.0-50>}
abi=${abi%-generic}
root=$(cd "$(dirname "$0")/.." && pwd)
upstream=${abi%-*}                     # 7.0.0
pkg=linux-source-$upstream

# Package versions look like 7.0.0-50.50 (sometimes with a +N suffix).
ver=$(apt-cache madison "$pkg" | awk -v a="$abi." '!v && $3 ~ "^"a {v=$3} END {print v}')  # no early exit: SIGPIPE + pipefail
[ -n "$ver" ] || { echo "no $pkg version for ABI $abi in apt (try: apt update)" >&2; exit 1; }

dst=$root/dkms/src/$abi
[ -e "$dst" ] && { echo "$dst already exists" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
(cd "$tmp" && apt-get download -q "$pkg=$ver")
dpkg-deb --fsys-tarfile "$tmp"/"$pkg"_*.deb \
	| tar -x --wildcards "*/$pkg.tar.bz2" -O \
	| tar -xj -C "$tmp" "$pkg/drivers/media/pci/intel"

intel=$tmp/$pkg/drivers/media/pci/intel
mkdir -p "$dst/ipu6"
cp "$intel/ipu-bridge.c" "$dst/"
cp "$intel"/ipu6/*.h "$dst/ipu6/"
for f in ipu6-isys.c ipu6-isys-csi2.c ipu6-fw-isys.c ipu6-isys-video.c ipu6-isys-queue.c \
	 ipu6-isys-subdev.c ipu6-isys-mcd-phy.c ipu6-isys-jsl-phy.c ipu6-isys-dwc-phy.c; do
	cp "$intel/ipu6/$f" "$dst/ipu6/"
done
echo "added $dst from $pkg $ver"
echo "next: tools/verify-build.sh $abi-generic"
