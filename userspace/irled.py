# SPDX-License-Identifier: MIT
# TI LM3643 IR illuminator (ACPI INT347D, I2C 0x63) on the X1 Carbon Gen 11 camera module.
# No kernel driver is bound to it; this talks I2C directly (needs root and the i2c-dev module).
# Register values follow ipu6-ir-face userspace/cloc-ir-led:
#   torch mode, both LEDs, code 0x3F (~89 mA). The Windows driver pulses ~360 mA in flash mode.
import fcntl, os, subprocess

I2C_SLAVE = 0x0703
REG_ENABLE, REG_TORCH1, REG_TORCH2, REG_FLAGS1, REG_FLAGS2, REG_ID = 0x01, 0x05, 0x06, 0x0A, 0x0B, 0x0C
ENABLE_STANDBY = 0x80                   # TX pin enabled, LEDs off
ENABLE_TORCH_BOTH = 0x80 | 0x08 | 0x03  # torch mode, LED1+LED2


class LM3643:
	def __init__(self, acpi="INT347D", addr=0x63, torch_code=0x3F):
		if not 0 <= torch_code <= 0x3F:
			raise ValueError("torch code above 0x3F is not allowed")
		self.torch_code = torch_code
		path = os.path.realpath(f"/sys/bus/i2c/devices/i2c-{acpi}:00")
		bus = next((p for p in path.split("/") if p.startswith("i2c-") and p[4:].isdigit()), None)
		if bus is None:
			raise RuntimeError(f"{acpi} I2C bus not found")
		if not os.path.exists(f"/dev/{bus}"):
			subprocess.run(["modprobe", "i2c-dev"], check=False)
		self.fd = os.open(f"/dev/{bus}", os.O_RDWR)
		fcntl.ioctl(self.fd, I2C_SLAVE, addr)
		if self.read(REG_ID) != 0x02:
			raise RuntimeError("LM3643 not found")

	def write(self, reg, val):
		os.write(self.fd, bytes([reg, val]))

	def read(self, reg):
		os.write(self.fd, bytes([reg]))
		return os.read(self.fd, 1)[0]

	def on(self):
		self.write(REG_TORCH1, 0x80 | self.torch_code)
		self.write(REG_TORCH2, 0x80 | self.torch_code)
		self.write(REG_ENABLE, ENABLE_TORCH_BOTH)

	def off(self):
		self.write(REG_ENABLE, ENABLE_STANDBY)

	def status(self):
		return {n: self.read(r) for n, r in (("enable", REG_ENABLE), ("torch1", REG_TORCH1),
						     ("torch2", REG_TORCH2), ("flags1", REG_FLAGS1), ("flags2", REG_FLAGS2))}
