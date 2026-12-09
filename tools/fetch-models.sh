#!/bin/bash
# SPDX-License-Identifier: MIT
# Download the face models from the OpenCV model zoo into models/ and verify them
# against models/SHA256SUMS. No root needed. Licenses: see models/README.md.
set -euo pipefail
dir=$(cd "$(dirname "$0")/../models" && pwd)
base=https://github.com/opencv/opencv_zoo/raw/main/models
declare -A src=(
	[face_detection_yunet_2023mar.onnx]=face_detection_yunet
	[face_recognition_sface_2021dec.onnx]=face_recognition_sface
)
for f in "${!src[@]}"; do
	if [ -f "$dir/$f" ] && (cd "$dir" && grep " $f\$" SHA256SUMS | sha256sum -c --quiet 2>/dev/null); then
		echo "ok       $f"; continue
	fi
	echo "fetching $f"
	curl -sSfL -o "$dir/$f.part" "$base/${src[$f]}/$f"
	mv "$dir/$f.part" "$dir/$f"
done
(cd "$dir" && sha256sum -c SHA256SUMS)
