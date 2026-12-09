# SPDX-License-Identifier: MIT
# Shared IR face engine for x1c11-face-authd and the dev tools.
# Raw OV9234 frames (Y10, 644x364) -> 8-bit -> YuNet face detection -> SFace embedding.
# Models: OpenCV model zoo (face_detection_yunet_2023mar, face_recognition_sface_2021dec).
import os
import numpy as np
import cv2

W, H, STRIDE = 644, 364, 1344          # STRIDE = bytes per line reported by the capture node
FRAME_BYTES = STRIDE * H
DET_MODEL = "face_detection_yunet_2023mar.onnx"
REC_MODEL = "face_recognition_sface_2021dec.onnx"
DET_SCORE = 0.7
# SFace cosine similarity; OpenCV's published threshold is 0.363. Raise it after
# collecting your own genuine/impostor scores (see the authd log lines).
MATCH_THRESHOLD = 0.45

# Fixed tone curve (as in ipu6-ir-face): black level 64, 336 counts above black -> 0..255,
# gamma 0.6. Deterministic, so the liveness check can compare emitter on vs off.
_x = np.clip((np.arange(1024, dtype=np.float32) - 64.0) / 336.0, 0.0, 1.0)
LUT = np.round(255.0 * _x ** 0.6).astype(np.uint8)


def raw_from_bytes(buf):
	"""One captured frame (bytes, FRAME_BYTES long) -> HxW uint16 array of 10-bit values."""
	return np.frombuffer(buf, dtype="<u2").reshape(H, STRIDE // 2)[:, :W] & 0x3FF


class Engine:
	def __init__(self, model_dir):
		self.clahe = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8))
		self.det = cv2.FaceDetectorYN.create(os.path.join(model_dir, DET_MODEL), "", (W, H), DET_SCORE, 0.3, 5)
		self.rec = cv2.FaceRecognizerSF.create(os.path.join(model_dir, REC_MODEL), "")

	def image(self, raw):
		g = self.clahe.apply(LUT[raw])
		return cv2.cvtColor(g, cv2.COLOR_GRAY2BGR)

	def detect(self, raw):
		"""Largest face as YuNet's 15-value row (x, y, w, h, 5 landmarks, score) or None."""
		_, faces = self.det.detect(self.image(raw))
		if faces is None or len(faces) == 0:
			return None
		return max(faces, key=lambda f: f[2] * f[3])

	def embed(self, raw, face):
		crop = self.rec.alignCrop(self.image(raw), face)
		return self.rec.feature(crop).flatten().astype(np.float32)

	def match(self, a, b):
		"""Cosine similarity of two embeddings (higher = more alike)."""
		return float(self.rec.match(a.reshape(1, -1), b.reshape(1, -1), cv2.FaceRecognizerSF_FR_COSINE))
