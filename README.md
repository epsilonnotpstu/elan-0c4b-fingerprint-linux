# ELAN 04f3:0c4b fingerprint reader on Manjaro and Arch Linux

Package recipe, test tools and login setup that make the ELAN `04f3:0c4b` touch sensor work, for example on a Lenovo IdeaPad 3 14ITL6.

With the `elan` driver in libfprint 1.94.100, enrolling on this sensor stops with `enroll-disconnected`, or enrols and then never matches. That driver treats the sensor as one you swipe, but it is one you touch. The `elanpress` driver in [libfprint merge request 654](https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/654) fixes this. It is not merged yet, so this repository packages it at a fixed commit.

**The driver is not my work.** Filip Spanne and Mohammad Nauman wrote it, with help from the testers in the merge request.

## Results on one laptop

| | Touches | Accepted at 0.87 |
|---|---|---|
| Enrolled finger, straight | 30 | 30 |
| Enrolled finger, turned | 10 | 6 |
| Wrong fingers (my other nine and two other people) | 130 | 0 |

An earlier, less careful enrolment accepted only 30 of 60 touches of the right finger, and 0 of 120 wrong ones. See the [full test report](docs/test-report.md).

Confirmed with a finger: KDE lock screen, SDDM login, `sudo` and admin dialogs (polkit). The password keeps working everywhere.

## Before you start

- **Your sensor must be `04f3:0c4b`.** Check with `lsusb -d 04f3:`. The driver covers four other ELAN sensors, but I did not test them.
- **This replaces a system library with unmerged code.** Neither Manjaro nor Arch supports that. Take a snapshot first.
- **A finger is a convenience, not a strong password.** 0 of 130 wrong touches still allows a real rate of up to about 2%.
- **The driver stores pictures of your fingerprint** in `/var/lib/fprint`, readable by root only. Without disk encryption, anyone holding the laptop can copy them.

## Use

Clone into a folder whose path has **no spaces**. One libfprint test fails otherwise.

```bash
sudo pacman -S --needed base-devel git meson glib2-devel gobject-introspection fprintd
git clone https://github.com/epsilonnotpstu/elan-0c4b-fingerprint-linux.git
cd elan-0c4b-fingerprint-linux
```

**1. Try it without installing.** This builds the driver and runs it only while the script runs. `enroll` replaces prints you enrolled earlier.

```bash
scripts/build.sh
scripts/fp-test.sh enroll right-index-finger
scripts/fp-test.sh verify
```

**2. Measure it.** Do this before you let it open anything:

```bash
scripts/fp-test.sh score genuine 30
scripts/fp-test.sh score genuine-tilted 10
scripts/fp-test.sh others
scripts/fp-test.sh score friend1 40
scripts/fp-test.sh report
```

Rest the finger and lift it; do not swipe. `others` asks for your other nine fingers. For `friend1`, **another person** makes the 40 touches.

Go on only if the report says `GATE: PASS`. If it fails, enrol again and repeat this step.

**3. Install.** The script takes a Timeshift snapshot and backs up your settings first.

```bash
(cd pkg && makepkg -s)
sudo scripts/login-setup.sh install
```

The KDE lock screen now accepts the finger.

**4. Turn on other logins, one at a time.** Keep a second terminal open with `sudo -i` until all of them work, and test finger and password after each step.

```bash
sudo scripts/login-setup.sh sudo
sudo scripts/login-setup.sh polkit
sudo scripts/login-setup.sh sddm
```

`sddm` also turns autologin off. At the login screen, leave the password empty, press Enter and touch the sensor within 15 seconds. The screen shows no fingerprint message.

Optional: ask for an administrator whenever someone adds a finger.

```bash
sudo scripts/login-setup.sh enroll-rule
```

**Undo:**

```bash
sudo scripts/login-setup.sh rollback
```

It takes the login changes out, keeps anything you changed since, and prints the commands that remove the prints and the driver.

To do the same by hand, follow the [step-by-step guide](docs/forum-guide.md).

If the build cannot find the commit, the merge request has moved on. Please open an issue.

## What is in here

| Path | Purpose |
|---|---|
| `pkg/PKGBUILD` | libfprint with `elanpress`, pinned to commit `94881904` |
| `scripts/build.sh` | build the driver for testing |
| `scripts/fp-test.sh` | enrol, verify and measure without installing |
| `scripts/login-setup.sh` | install, turn on logins, roll back |
| `pam/` | the exact lines and files that get added |
| `tests/login-setup-test.sh` | checks the login setup on a copy, without root |

## Never publish

`/var/lib/fprint`, frame dumps and USB captures contain your fingerprint. You cannot change a fingerprint. The logs in `logs/` contain your user name. `.gitignore` keeps these out of the repository.

## Licence

Scripts, PAM files and documents: [MIT](LICENSE). `pkg/PKGBUILD` is based on Arch Linux's recipe and stays under 0BSD. libfprint itself, including `elanpress`, is LGPL-2.1-or-later and is downloaded, not included.

Made with help from an AI assistant. The measurements are from real touches on real hardware.
