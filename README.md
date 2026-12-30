# x1c11-ir-camera

IR camera, IR face login and presence auto-lock on Linux for the **Lenovo ThinkPad X1 Carbon
Gen 11** with the MIPI "computer vision" camera (Intel IPU6 + OmniVision OV9234 IR sensor +
TI LM3643 IR illuminator + Lattice vision chip), packaged for **Ubuntu 26.04**.

Built on [carboniste-it/ipu6-ir-face](https://github.com/carboniste-it/ipu6-ir-face),
which found the kernel fix that makes this sensor stream. This repository repackages
it so the kernel modules are rebuilt from **Ubuntu's own kernel source plus two
small patches**, and adds a face-login service that needs only Ubuntu packages. The presence
auto-lock (the laptop's "computer vision" feature) is not from that project; it was worked out
here and is independent of the rest.

> **Status:** developed and tested on one machine (21HM, Ubuntu 26.04, kernels 7.0.0-44 and
> 7.0.0-48); one X1 Carbon Gen 10 is [reported to work](#other-machines). It replaces two IPU6 kernel modules and adds a PAM module that can
> unlock `sudo`; the optional presence service can lock your session, watches input devices for
> activity and taps a key on the lock screen. Read [Security](#security) first. No warranty.
> Not affiliated with Lenovo, Intel, Microsoft or Canonical.

> **AI-assisted:** this project was built with [Claude Code](https://claude.com/claude-code),
> Anthropic's AI coding assistant. The review of the upstream project, the DKMS
> repackaging, the face-login service, the research into the vision chip, the presence
> service, the scripts and this documentation were written with it; every step was run and checked on the author's own laptop.

## Which camera option
The X1 Carbon Gen 11 was sold with different cameras, and what this repository can do depends on
the one in your machine. Everything here was developed and tested on **one** laptop, which has the
top option: FHD RGB + IR camera on MIPI (Intel IPU6) **with "computer vision"**.

| Your camera | Kernel part and IR face login (steps 1–4) | Presence auto-lock (step 5) |
|---|---|---|
| RGB + IR on MIPI, with computer vision | yes (tested) | yes (tested) |
| RGB + IR hybrid (USB) | **not needed, not applicable**: reportedly works out of the box as a normal USB camera | **no**: the vision chip is not there |
| RGB only | no IR sensor | no |

This repository is for the first row. Its face-login service captures from the IPU6 sensor
directly, so it does not work with a USB IR camera; use a generic tool such as Howdy there.
Check what you have before installing:
```bash
ls /sys/bus/acpi/devices/ | grep OVTI9234      # the MIPI IR sensor this repository is for
ls /dev/HID-SENSOR-2000e1.*.auto               # sensor-hub custom sensors (needed for step 5)
```
Presence auto-lock needs the vision chip's sensors ("Lenovo leave sense", "Lenovo availability");
`tools/presence-install.sh install` checks for them and stops if they are missing.

### Other machines
Reported by users, not tested by the author:

| Machine | Kernel part and IR face login | Presence auto-lock |
|---|---|---|
| X1 Carbon Gen 10 (21CB, Alder Lake IPU6 `8086:465d`, camera module `6BF115T2`, kernel 7.0.0-56) | works ([#1](https://github.com/eunwoo1104/x1c11-ir-camera/pull/1)) | not tried; the sensors exist and report data |

The `ov9234` driver binds only to the camera module it was tested with, `6BF115T2` (the ACPI
`_DDN` of the sensor). With any other module it stops and names the module it found:
```bash
journalctl -k -b | grep ov9234     # camera module is "…", expected "6BF115T2": stopping
```
To try such a module anyway, set the driver's `any_module` parameter and reboot. Nothing is known
about other modules; this is at your own risk, and a report of the result is welcome.
```bash
echo "options ov9234 any_module=1" | sudo tee /etc/modprobe.d/x1c11-ov9234.conf
```

## What works
| | |
|---|---|
| RGB webcam (OV2740) | unchanged, keeps working through Intel's camera HAL / `v4l2-relayd` |
| IR sensor (OV9234) | 644×364 Y10 at 30 fps |
| IR illuminator (LM3643) | torch mode during face login only |
| Face login | `sudo`, `su`, GDM login and lock screen, polkit — same places as fingerprint (`common-auth`); falls through to fingerprint, then password |
| Typical unlock time | 1.5–1.8 s (about 0.7 s is sensor start-up) |
| Presence auto-lock | locks about 13 s after you walk away (vision chip, no camera LED); wakes the locked screen and starts face login when you come back (unlocked about 3 s after the chip sees you); optional dimming while you look away |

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

**Presence auto-lock (`userspace/x1c11-presenced`).** The "computer vision" option is a Lattice
CrossLink-NX chip that watches the camera by itself and reports through the Intel sensor hub (ISH)
as HID custom sensors; Linux already binds them (`hid_sensor_custom`), they only have to be
enabled. A root service reads two of them: "Lenovo leave sense" (somebody there / left / not
looking at the screen) and "Lenovo availability" (1 = the chip can see, 2 = it cannot). It locks
the session when the chip saw you leave and neither the chip nor keyboard/mouse showed anybody for
`LOCK_DELAY` seconds. When it sees somebody appear in front of a locked session, it taps Left Ctrl
on a short-lived virtual keyboard: GNOME's lock screen then wakes the display and shows the unlock
prompt, which starts PAM and with it face login. With the shutter closed or in a dark room the chip cannot see
(value 2) and reports "left" anyway, so in that state the service does nothing at all and the
normal idle lock of the desktop applies. Measurements and report layout:
[docs/computer-vision-research.ko.md](docs/computer-vision-research.ko.md) (Korean).

## Security
- **Not as strong as Windows Hello**, although the hardware is the same 2-D IR camera and
  illuminator (neither uses depth sensing). The difference is software: Hello uses matching
  and anti-spoofing models trained on IR images and certified for a false accept rate, and
  can isolate matching and templates from the OS. Here a general-purpose face model (SFace)
  runs on IR frames in a root service, liveness is a few hand-written rules on the
  illuminator's reflection, and nothing checks that your eyes are open. A phone screen fails
  (it emits no IR) and a flat print should fail, but rejection of prints and of other
  people's faces has not been measured. Treat this as convenience, not a vault.
- **It unlocks `sudo`** once `pam-on` is run, the same as fingerprint. Use `pam-off` if
  you don't want that.
- The camera is not used for SSH sessions, for non-local `PAM_RHOST`, or with the lid closed.
- Only 128-number face embeddings are stored (`/var/lib/x1c11-ir/faces/`, root-only), no images.
- The white camera LED lights while the IR sensor streams; this is the kernel's privacy
  LED and is left on purpose.
- Presence auto-lock keeps the vision chip watching all the time, **without the camera LED**.
  Only a few status bytes reach the computer, no images; `x1c11-presence off` (or the panel
  toggle, or stopping the service) really disables the sensors, and the shutter blocks the chip like any camera. It is a convenience: it does
  not lock in the dark, with the shutter closed, or (by default) with an external display.
- Wake on return reacts to *anybody* the chip sees, not only you: the screen lights up, the IR
  illuminator runs for a face check, and the password prompt is shown if that fails. It never
  unlocks by itself; unlocking is still face, fingerprint or password through PAM.
- To wake the lock screen the presence service creates a virtual keyboard for about two seconds and
  taps Left Ctrl on it; it registers no other key and the device is removed again right away.
- While a lock or dim countdown runs, the presence service opens the input devices as root to notice
  that *something* was pressed or moved; the events are discarded unread and nothing is stored.
- The illuminator runs at torch code 0x3F (~89 mA), below the ~360 mA flash pulses of the
  Windows driver, and is switched off before and after the service runs.

## Install
Requirements: ThinkPad X1 Carbon Gen 11 with a matching camera (see [Which camera option](#which-camera-option)),
Ubuntu 26.04 and the matching `linux-headers`. The steps below are also the checklist after a fresh install.

**0. RGB webcam first.** The IR side needs the same IPU6 stack. The Intel camera HAL comes
from Lenovo's OEM archive (component `sutton`), the rest from Ubuntu:
```bash
sudo apt install ubuntu-oem-keyring
sudo add-apt-repository "deb http://lenovo.archive.canonical.com/ resolute sutton"
sudo apt install libcamhal-ipu6ep linux-modules-ipu6-generic-hwe-26.04 v4l2-relayd gstreamer1.0-icamera v4l-utils
sudo reboot
sudo tools/rgb-fhd.sh                      # optional: 1920x1080 instead of 1280x720 (revert: rgb-fhd.sh revert)
```
- `libcamhal-ipu6ep` is the HAL for this laptop's Raptor Lake IPU6; `libcamhal-ipu6epmtl`
  (Meteor Lake) is the wrong one. Its install script writes `/etc/modprobe.d/v4l2loopback.conf`
  and `/etc/v4l2-relayd.d/default.conf` (`VIDEOSRC=icamerasrc …`, label `Intel MIPI Camera`);
  nothing has to be edited by hand.
- `linux-modules-ipu6-generic-hwe-26.04` carries the prebuilt `intel-ipu6-psys` for every
  kernel update. `ubuntu-drivers` also offers `intel-ipu6-dkms`, which builds the same
  modules again and is not needed.
- After the reboot `systemctl is-active v4l2-relayd@default` should say `active` and
  `v4l2-ctl --list-devices` should list `Intel MIPI Camera`.

Check that the webcam shows a picture before going on. This step was reconstructed from the
tested machine's package history, where it was reached with some detours; it has not been
replayed on a clean install yet.

**1. Kernel modules.** The repository only carries sources for the kernels listed in
`dkms/src/`; add yours first if it is missing (no root needed):
```bash
sudo apt install dkms
ls dkms/src/; uname -r
tools/import-ubuntu-src.sh "$(uname -r | sed 's/-generic$//')"   # only if your kernel is not listed
tools/verify-build.sh                      # no root: proves the snapshot matches your kernel
sudo tools/dkms-install.sh install          # asks about the kernel guard, see below
```
`install` ends with one question: may apt keep installing new kernels on its own (default), or
should kernel upgrades wait until the modules are verified for the new kernel (the *kernel guard*,
see [When a new kernel arrives](#when-a-new-kernel-arrives))? `--hold-kernel` / `--no-hold-kernel`
answer it on the command line; `sudo tools/kernel-upgrade.sh guard on|off` changes it later.

With Secure Boot, the first DKMS install on a fresh system creates a signing key (MOK) and
asks for a one-time password; at the next boot choose **Enroll MOK** in the blue MOK
manager and enter it, or the modules will not load. If a patch in `dkms/patches/` has been
merged into your kernel, `prepare.sh` skips it; if it conflicts, the build stops. A kernel
without a snapshot is skipped by DKMS and keeps its stock modules (RGB webcam only).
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

**5. Presence auto-lock** (optional; independent of steps 1–4, needs only the stock kernel, but
only works with the computer-vision camera option)
```bash
sudo tools/presence-install.sh install
tools/presence-install.sh extension        # optional GNOME quick-settings toggle; as your user, no sudo
journalctl -b -t x1c11-presenced -f        # walk away: "leave", then "lock"; come back: "leave" (present 1), "wake"
```
Log events: `avail` (1 = the chip can see, 2 = it cannot), `leave` (`present`, `away` = not looking),
`lock` / `lock-skipped` (with the reason), `wake`, `dim` / `undim`, `command` (a switch was changed).
Locking goes through logind and should work on any desktop; waking the lock screen and the panel
toggle were only tested with GNOME Shell 50 on Wayland.

Switch it without sudo (active local user only, not over SSH), from the panel toggle or:
```bash
x1c11-presence                             # status: what is on, what the chip reports
x1c11-presence off | on                    # off really disables the sensors
x1c11-presence lock on|off                 # lock when you leave
x1c11-presence wake on|off                 # wake the locked screen and show the unlock prompt when you return
x1c11-presence dim on|off                  # dim while you look away (head turned or raised;
                                           # looking down and eyes-only glances are not detected)
x1c11-presence pause 30 | resume           # sensors off for 30 minutes, then back by itself
```
The switches survive reboots (`/var/lib/x1c11-presence/state.json`). Delays and the dim level are in
`/etc/x1c11-presence.conf`, followed by `sudo systemctl restart x1c11-presenced`. Nothing is shared
with the face-login service: settings, state and files are separate, and either can be installed or
removed without the other. The panel toggle is written for
GNOME Shell 50; after installing it, log out and in once and run
`gnome-extensions enable x1c11-presence@x1c11-ir-camera`. To try the rules without locking:
`sudo systemctl stop x1c11-presenced; sudo /usr/local/libexec/x1c11-presence/x1c11-presenced --dry-run`.

## When a new kernel arrives
The modules are rebuilt from a source snapshot of exactly that kernel, so every new kernel needs a
new snapshot first. `tools/kernel-upgrade.sh` does the whole upgrade and refuses it when the modules
would not survive:
```bash
tools/kernel-upgrade.sh check              # no root: fetch the snapshot, verify the build for the newest kernel in apt
sudo tools/kernel-upgrade.sh install       # check again, then install that kernel together with the modules
```
`check` downloads the new kernel's headers and stock modules without installing them and runs
`tools/verify-build.sh` against them: the snapshot must match the stock modules, the patches must
apply, the three modules must build. That proves the build, not the camera: after the reboot run
`tools/post-reboot-check.sh`, and pick the previous kernel in GRUB if something is wrong. A new
snapshot in `dkms/src/` is worth committing.

What happens when apt upgrades on its own depends on the **kernel guard**:

| | guard on | guard off (default) |
|---|---|---|
| `apt upgrade`, unattended upgrades | kernel metapackages are held, everything else upgrades | new kernels are installed as usual |
| new kernel without a snapshot | never installed | installed; DKMS skips it, so no IR camera and no face login on it (fingerprint, password, RGB webcam and presence still work) until `sudo tools/kernel-upgrade.sh install` |
| kernel security fixes | wait until you run `install` | arrive automatically |

```bash
sudo tools/kernel-upgrade.sh guard on|off  # apt-mark hold / unhold on the installed linux-*-generic* metapackages
tools/kernel-upgrade.sh guard              # show the state
tools/kernel-upgrade.sh notify on|off      # as your user: check once a day, desktop notification when there is something to do
```
The notification says either that a kernel is verified and can be installed (repeated daily until
you do), or that the modules fail on it (once per kernel). It needs the repository to stay where it is.

After changing anything under `dkms/` (new patch, new version): `sudo tools/dkms-install.sh reinstall`.

## Uninstall
```bash
tools/presence-install.sh extension-remove # panel toggle (as your user)
sudo tools/presence-install.sh remove --purge   # presence auto-lock service, its state and settings
sudo tools/face-install.sh remove --purge  # service, PAM entry, enrolled faces
tools/kernel-upgrade.sh notify off         # daily kernel check, if enabled (as your user)
sudo tools/dkms-install.sh remove          # stock IPU6 modules come back after reboot; releases the kernel guard
sudo rm /etc/dracut.conf.d/90-x1c11-no-ipu6.conf && sudo dracut -f --regenerate-all
```

## Repository layout
| Path | |
|---|---|
| `dkms/` | DKMS package: `prepare.sh` (PRE_BUILD), `patches/`, `src/<abi>/`, `ov9234.c` |
| `system/dracut/` | initramfs exclusion |
| `userspace/` | face-login service, PAM client, illuminator helper, presence service and its CLI, config, unit files |
| `gnome-extension/` | quick-settings toggle for the presence service |
| `tools/` | install, verification, capture and development scripts |
| `models/` | checksums and licenses of the downloaded models |
| `docs/` | review of the upstream project and research notes on the vision chip (Korean) |

Development without hardware: `tools/dev-face-test.py` and `tools/dev-authd-sim.py` run
detection, recognition and the whole service session on recorded captures
(needs `opencv-python-headless==4.10.*` and `numpy`). `tools/dev-presence-probe.sh` records the
presence sensors, `tools/dev-presenced-sim.py` replays such recordings through the auto-lock rules.

## Changelog
- DKMS 0.1.4: `ov9234` logs the camera module's name when it is not `6BF115T2` instead of stopping
  silently; `any_module=1` tries other modules. X1 Carbon Gen 10 reported working
  ([#1](https://github.com/eunwoo1104/x1c11-ir-camera/pull/1), by @maxswjeon).
- DKMS 0.1.3: a kernel without a source snapshot is skipped instead of failing the kernel package's
  installation (which left the new kernel without initramfs and boot entry).
  `tools/kernel-upgrade.sh`: verify a new kernel before installing it, optional kernel guard
  (held metapackages) and daily desktop notification; `dkms-install.sh reinstall`, and `remove`
  now also removes older registered versions.
- userspace: `x1c11-presenced`, presence auto-lock and optional look-away dimming from the vision
  chip's ISH sensors, switched with `x1c11-presence` or a GNOME quick-settings toggle;
  `tools/presence-install.sh`. Settings, state and files are separate from face login.
  Wake on return: the locked screen wakes and shows the unlock prompt when you come back.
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
- `dkms/`: GPL-2.0-only (`dkms/COPYING`). `userspace/`, `tools/`, `system/`, `gnome-extension/`: MIT (`LICENSE`).
- Presence auto-lock (`x1c11-presenced`, `x1c11-presence`, the GNOME extension) is original to this
  repository; the sensor report layout was found by observation, not from vendor documentation.
- Face models: YuNet (MIT), SFace (Apache-2.0), from the OpenCV model zoo; not redistributed here.
- Details and provenance: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
