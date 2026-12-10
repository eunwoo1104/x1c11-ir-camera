# x1c11-ir-camera

IR camera and IR face login on Linux for the **Lenovo ThinkPad X1 Carbon Gen 11**
(Intel IPU6 + OmniVision OV9234 IR sensor + TI LM3643 IR illuminator), packaged for
**Ubuntu 26.04**.

Built on [carboniste-it/ipu6-ir-face](https://github.com/carboniste-it/ipu6-ir-face),
which found the kernel fix that makes this sensor stream. This repository repackages
it so the kernel modules are rebuilt from **Ubuntu's own kernel source plus two
small patches**, and adds a face-login service that needs only Ubuntu packages.

> **Status:** works on one machine (21HM, Ubuntu 26.04, kernels 7.0.0-44 and
> 7.0.0-48). It replaces two IPU6 kernel modules and adds a PAM module that can
> unlock `sudo`. Read [Security](#security) first. No warranty.
> Not affiliated with Lenovo, Intel, Microsoft or Canonical.

> **AI-assisted:** this project was built with [Claude Code](https://claude.com/claude-code),
> Anthropic's AI coding assistant. The review of the upstream project, the DKMS
> repackaging, the face-login service, the scripts and this documentation were written
> with it; every step was run and checked on the author's own laptop.

## What works
| | |
|---|---|
| RGB webcam (OV2740) | unchanged, keeps working through Intel's camera HAL / `v4l2-relayd` |
| IR sensor (OV9234) | 644×364 Y10 at 30 fps |
| IR illuminator (LM3643) | torch mode during face login only |
| Face login | `sudo`, `su`, GDM login and lock screen, polkit — same places as fingerprint (`common-auth`); falls through to fingerprint, then password |
| Typical unlock time | 1.5–1.8 s (about 0.7 s is sensor start-up) |

## How it works
**Kernel (`dkms/`).** The IR sensor is a one-lane CSI-2 sensor on IPU6 MCD PHY port B.
Upstream Linux programs that case with a register table that never produces frames;
patch 0001 uses the two-lane port-B table instead, as the Windows driver does. Patch
0002 adds `OVTI9234` to `ipu-bridge`. `ov9234.c` is an out-of-tree sensor driver.
The DKMS package builds `ipu-bridge`, `intel-ipu6-isys` and `ov9234` from
`dkms/src/<kernel ABI>/` (unmodified Ubuntu source) plus those patches. Kernels without
a source snapshot are **refused on purpose**: they boot with their stock modules, so the
RGB webcam keeps working and only IR is missing until a snapshot is added.

**initramfs (`system/dracut/`).** On Ubuntu 26.04, dracut can put `intel-ipu6` into the
initramfs without its firmware, because the module declares none; IPU6 then probes
before the root switch and fails with `-ENOENT`, taking the RGB webcam down too. The
config keeps the IPU6 stack out of the initramfs. The camera is not needed to boot.

**Face login (`userspace/`).** A root service (`x1c11-face-authd`) streams raw IR
frames, turns the illuminator on, detects the face with OpenCV **YuNet**, and compares
an **SFace** embedding with the enrolled ones. It then blinks the illuminator off and on:
a real face must brighten much more than the background and show 3-D shading (liveness).
`x1c11-face` is the `pam_exec` client and command-line tool.

## Security
- **Not as strong as Windows Hello.** Liveness uses the IR illuminator's reflection, not
  depth sensing, and does not check that your eyes are open. A phone screen fails (it
  emits no IR) and a flat print should fail, but treat this as convenience, not a vault.
- **It unlocks `sudo`** once `pam-on` is run, the same as fingerprint. Use `pam-off` if
  you don't want that.
- The camera is not used for SSH sessions, for non-local `PAM_RHOST`, or with the lid closed.
- Only 128-number face embeddings are stored (`/var/lib/x1c11-ir/faces/`, root-only), no images.
- The white camera LED lights while the IR sensor streams; this is the kernel's privacy
  LED and is left on purpose.
- The illuminator runs at torch code 0x3F (~89 mA), below the ~360 mA flash pulses of the
  Windows driver, and is switched off before and after the service runs.

## Install
Requirements: ThinkPad X1 Carbon Gen 11 with the IR camera option, Ubuntu 26.04 and
the matching `linux-headers`. The steps below are also the checklist after a fresh install.

**0. RGB webcam first.** The IR side needs the same IPU6 stack. On the tested machine the
Intel camera HAL came from Lenovo's OEM archive (component `sutton`), the rest from Ubuntu:
```bash
sudo apt install ubuntu-oem-keyring
sudo add-apt-repository "deb http://lenovo.archive.canonical.com/ resolute sutton"
sudo ubuntu-drivers install                # here: libcamhal-ipu6ep, intel-ipu6-dkms, …
sudo apt install linux-modules-ipu6-generic-hwe-26.04 v4l2-relayd gstreamer1.0-icamera v4l-utils
sudo tools/rgb-fhd.sh                      # optional: 1920x1080 instead of 1280x720 (revert: rgb-fhd.sh revert)
```
Check that the webcam shows a picture before going on.

**1. Kernel modules.** The repository only carries sources for the kernels listed in
`dkms/src/`; add yours first if it is missing (no root needed):
```bash
sudo apt install dkms
ls dkms/src/; uname -r
tools/import-ubuntu-src.sh "$(uname -r | sed 's/-generic$//')"   # only if your kernel is not listed
tools/verify-build.sh                      # no root: proves the snapshot matches your kernel
sudo tools/dkms-install.sh install
```
With Secure Boot, the first DKMS install on a fresh system creates a signing key (MOK) and
asks for a one-time password; at the next boot choose **Enroll MOK** in the blue MOK
manager and enter it, or the modules will not load. If a patch in `dkms/patches/` has been
merged into your kernel, `prepare.sh` skips it; if it conflicts, the build stops and that
kernel keeps its stock modules.
**2. Keep IPU6 out of the initramfs**
```bash
sudo install -m644 system/dracut/90-x1c11-no-ipu6.conf /etc/dracut.conf.d/
sudo dracut -f --kver "$(uname -r)"        # repeat for other installed kernels
```
**3. Reboot and check** — expect `Connected 2 cameras` and `OVTI9234:00 -> ov9234`.
```bash
tools/post-reboot-check.sh
sudo tools/ir-capture-test.sh --led        # optional: saves a raw clip and PGM frames to captures/
```
**4. Face login**
```bash
sudo apt install python3-opencv python3-numpy v4l-utils
tools/fetch-models.sh                      # downloads and checks the two ONNX models
sudo tools/face-install.sh install
sudo x1c11-face enroll                     # look at the screen
x1c11-face test
sudo tools/face-install.sh pam-on
```
Logs, with similarity and liveness values for every attempt:
```bash
journalctl -b -t x1c11-face -t x1c11-face-authd -n 20
```
Settings (threshold, timeout, illuminator current, liveness limits): `/etc/x1c11-ir.conf`.
Enrolled faces live in `/var/lib/x1c11-ir/` and are lost on reinstall; just enroll again.

## When a new kernel arrives
```bash
tools/import-ubuntu-src.sh 7.0.0-NN        # pristine source from Ubuntu's linux-source package
tools/verify-build.sh 7.0.0-NN-generic
sudo tools/dkms-install.sh remove && sudo tools/dkms-install.sh install
```

## Uninstall
```bash
sudo tools/face-install.sh remove --purge  # service, PAM entry, enrolled faces
sudo tools/dkms-install.sh remove          # stock IPU6 modules come back after reboot
sudo rm /etc/dracut.conf.d/90-x1c11-no-ipu6.conf && sudo dracut -f --regenerate-all
```

## Repository layout
| Path | |
|---|---|
| `dkms/` | DKMS package: `prepare.sh` (PRE_BUILD), `patches/`, `src/<abi>/`, `ov9234.c` |
| `system/dracut/` | initramfs exclusion |
| `userspace/` | face-login service, PAM client, illuminator helper, config, unit file |
| `tools/` | install, verification, capture and development scripts |
| `models/` | checksums and licenses of the downloaded models |
| `docs/` | review of the upstream project (Korean) |

Development without hardware: `tools/dev-face-test.py` and `tools/dev-authd-sim.py` run
detection, recognition and the whole service session on recorded captures
(needs `opencv-python-headless==4.10.*` and `numpy`).

## Changelog
- userspace: liveness retries once within the deadline (head movement, glitches); the face is
  re-detected after the blink and must not have moved (IoU); logs now include absolute face and
  background brightness, face width and saturation for every blink.
- DKMS 0.1.2: `prepare.sh` skips patches already merged into the kernel source and stops with a clear
  message on conflicts; `tools/rgb-fhd.sh`; fresh-install checklist in this README.
- DKMS 0.1.1: `ov9234` waits (`-EPROBE_DEFER`) for ipu-bridge's fwnode endpoint instead of
  failing for good when IPU6 probes late.
- userspace: illuminator is switched on only after the first frame arrives (saves ~0.7 s of glow).
- userspace: `sudo` sets `PAM_RHOST` to the local hostname, and zsh themes export variables such
  as `_P9K_SSH_TTY`; neither is treated as a remote/SSH session any more. Skips are logged.
- DKMS 0.1.0: first version.

## Credits and licenses
- Kernel fix, OV9234 driver and the original face-login design:
  [carboniste-it/ipu6-ir-face](https://github.com/carboniste-it/ipu6-ir-face) by Dan Person.
- `dkms/`: GPL-2.0-only (`dkms/COPYING`). `userspace/`, `tools/`, `system/`: MIT (`LICENSE`).
- Face models: YuNet (MIT), SFace (Apache-2.0), from the OpenCV model zoo; not redistributed here.
- Details and provenance: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
