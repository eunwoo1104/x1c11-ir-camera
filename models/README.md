# Face models

Not stored in this repository. Run `tools/fetch-models.sh` to download them from
the [OpenCV model zoo](https://github.com/opencv/opencv_zoo); the files are
checked against `SHA256SUMS`, and `tools/face-install.sh install` checks them again.

| File | Purpose | License |
|---|---|---|
| `face_detection_yunet_2023mar.onnx` | YuNet face detector | [MIT](https://github.com/opencv/opencv_zoo/blob/main/models/face_detection_yunet/LICENSE) — Copyright (c) 2020 Shiqi Yu |
| `face_recognition_sface_2021dec.onnx` | SFace face embedding (128-d) | [Apache-2.0](https://github.com/opencv/opencv_zoo/blob/main/models/face_recognition_sface/LICENSE) |

`tools/face-install.sh` copies them to `/usr/local/share/x1c11-ir/models/`.
