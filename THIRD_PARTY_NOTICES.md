# Third-party notices

## Linux kernel sources — GPL-2.0-only
`dkms/src/<abi>/` holds unmodified excerpts of Ubuntu's Linux kernel source
(`drivers/media/pci/intel/ipu-bridge.c` and the IPU6 ISYS files from
`drivers/media/pci/intel/ipu6/`), taken from the official `linux-source-7.0.0`
packages (7.0.0-44.44, 7.0.0-48.48) by `tools/import-ubuntu-src.sh`.
Copyright notices and SPDX headers are kept as in the original files.
License text: `dkms/COPYING`.

## Kernel patches — GPL-2.0-only
`dkms/patches/0001-*.patch` and `0002-*.patch` are by Dan Person, from
[carboniste-it/ipu6-ir-face](https://github.com/carboniste-it/ipu6-ir-face)
(`upstream-patches/`), as submitted to the linux-media mailing list on 2026-10-19.
They are included unchanged.

## OV9234 sensor driver — GPL-2.0
`dkms/ov9234.c` is from [carboniste-it/ipu6-ir-face](https://github.com/carboniste-it/ipu6-ir-face)
(`dkms/ov9234.c`), which is based on the Linux `ov2740` driver
(Copyright (c) 2020 Intel Corporation). Changes here: probe waits with
`-EPROBE_DEFER` until ipu-bridge has created the sensor's fwnode endpoint.

According to the upstream README, the sensor's mode and initialisation register
tables were recovered from the I²C traffic of the vendor's Windows driver; they
are not derived from a public datasheet. Anyone upstreaming an OV9234 driver
should re-derive them from documentation.

## Face authentication userspace — MIT
The face-login files in `userspace/` (`x1c11-face-authd`, `x1c11-face`, `irface.py`, `irled.py`,
`x1c11-ir-led`) are adapted from `userspace/` of
[carboniste-it/ipu6-ir-face](https://github.com/carboniste-it/ipu6-ir-face)
(MIT, Copyright (c) 2026 The ipu6-ir-face authors): the IR capture pipeline,
the LM3643 illuminator register settings, and the illuminator-blink liveness
check. Face detection and recognition were changed from dlib to OpenCV.

## Presence auto-lock — MIT, original
`userspace/x1c11-presenced`, `userspace/x1c11-presence`, `gnome-extension/` and the `presence`
tools are not derived from another project. The meaning of the sensor reports was worked out by
recording them on one laptop (`docs/computer-vision-research.ko.md`); no vendor code, firmware
or documentation is included.

## Face models (not included, downloaded by `tools/fetch-models.sh`)
| File | Source | License |
|---|---|---|
| `face_detection_yunet_2023mar.onnx` | [OpenCV model zoo](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet), from [libfacedetection.train](https://github.com/ShiqiYu/libfacedetection.train) | MIT, Copyright (c) 2020 Shiqi Yu |
| `face_recognition_sface_2021dec.onnx` | [OpenCV model zoo](https://github.com/opencv/opencv_zoo/tree/main/models/face_recognition_sface) | Apache-2.0 |

## Trademarks
ThinkPad and Lenovo are trademarks of Lenovo. Intel is a trademark of Intel
Corporation. Windows Hello is a trademark of Microsoft Corporation. Ubuntu is a
trademark of Canonical Ltd. They are used here only to describe compatible
hardware and software; this project is not affiliated with or endorsed by any
of these companies.
