# ELAN 04f3:0c4b fingerprint reader working on Manjaro (Lenovo, "enroll-disconnected" fix)

*Written with help from an AI assistant. I set this up on my own laptop: IdeaPad 3 14ITL6, KDE Plasma 6.8, SDDM.*

If `fprintd-enroll` stops with `enroll-disconnected`, or enrols but never matches, this may be for you. The stock driver treats this small touch sensor as a swipe sensor. A new driver, `elanpress`, treats it as a touch sensor. It is [merge request 654](https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/654) and is **not part of libfprint yet**.

## Is it your sensor?

```bash
lsusb -d 04f3:
```

The driver covers `04f3:0c3d`, `0c4b`, `0c4d`, `0c63` and `0c6e`. I only tested `0c4b`. If your ID is not in this list, stop here.

## Read this first

- This replaces a system library with unmerged code, and Manjaro does not support that. Make a Timeshift snapshot first.
- Treat the finger as a convenience, not as a replacement for a strong password. The sensor sees about 4 x 4 mm. In my test 0 of 130 wrong touches got in, which still allows a real rate of up to about 2%. In an earlier enrolment another person's finger came close to the default limit (0.832, limit 0.85).
- The driver stores **pictures of your fingerprint** in `/var/lib/fprint`, readable by root only. Without disk encryption, anyone who has the laptop can copy them.
- Never post those files, or USB captures of a scan.

## 1. Install

```bash
sudo pacman -S --needed base-devel git fprintd
```

Save the PKGBUILD below in an empty folder **whose path has no spaces**, then:

```bash
makepkg -si
```

pacman says the package conflicts with `libfprint` and asks to remove it. The default answer is No, so type `y`.

<details><summary>PKGBUILD</summary>

```bash
# SPDX-License-Identifier: 0BSD
# Based on Arch Linux's libfprint package (Jan Alexander Steffens, Tom Gundersen,
# Thomas Baechler).
#
# libfprint with the "elanpress" driver from upstream merge request 654, which
# drives small ELAN touch sensors (04f3:0c3d 0c4b 0c4d 0c63 0c6e) as press
# sensors. The commit is pinned: a later push to the merge request does not
# change what this builds.
# https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/654
#
# Go back to the official package with: sudo pacman -S libfprint

pkgname=libfprint-elanpress-mr654
_commit=948819042630c46ac1f2a6a4bb6e561851a9b10a
pkgver=1.94.100.r42.g94881904
pkgrel=1
pkgdesc="Library for fingerprint readers, with the elanpress driver for ELAN touch sensors such as 04f3:0c4b"
url="https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/654"
arch=(x86_64)
license=(LGPL-2.1-or-later)
depends=(
  glib2
  glibc
  libgcc
  libgudev
  libgusb
  openssl
  pixman
)
makedepends=(
  git
  glib2-devel
  gobject-introspection
  meson
  systemd
)
checkdepends=(
  cairo
  python-cairo
  python-gobject
  umockdev
)
provides=("libfprint=${pkgver%%.r*}" libfprint-2.so)
conflicts=(libfprint)
# makepkg makes a mirror clone, which includes the merge request refs
source=("libfprint::git+https://gitlab.freedesktop.org/libfprint/libfprint.git#commit=$_commit")
b2sums=('SKIP')

pkgver() {
  cd libfprint
  git describe --long --tags --abbrev=8 | sed 's/^v//;s/-\([0-9]*\)-g/.r\1.g/'
}

build() {
  arch-meson libfprint build \
    -D drivers=all \
    -D doc=false \
    -D installed-tests=false
  meson compile -C build
}

check() {
  meson test -C build --print-errorlogs
}

package() {
  meson install -C build --destdir "$pkgdir"
}
```

</details>

I use a slightly stricter match than the default. For the `0c4b` only:

```bash
sudo systemctl edit fprintd
```

Paste this between the two comment blocks at the top, not at the end, and save:

```ini
[Service]
Environment=FP_ELANPRESS_THRESHOLD=0.87
```

```bash
sudo systemctl restart fprintd
```

## 2. Enrol

```bash
fprintd-enroll -f right-index-finger
```

- It takes 40 touches. **Rest the finger, then lift it completely. Do not swipe.**
- Hold your hand the way you will when logging in. Shift the finger a little each time, and turn it slightly for some touches.
- Keep the sensor dry. Touches on a pad that was probably wet were rejected.

Check it with the right finger, and then with a wrong one:

```bash
fprintd-verify
```

## 3. Lock screen

Nothing to do. KDE offers the fingerprint as soon as a finger is enrolled.

## 4. sudo and admin dialogs

Open a second terminal with `sudo -i` and **leave it open until everything works**. It is your way back if something breaks.

Make a backup and open the file. In nano, save with Ctrl+O and Enter, and leave with Ctrl+X.

```bash
sudo cp /etc/pam.d/sudo /root/sudo.pam.bak
sudo nano /etc/pam.d/sudo
```

Add these two lines above the first line that starts with `auth`:

```
auth  requisite   pam_faillock.so preauth
auth  sufficient  pam_fprintd.so max-tries=2 timeout=10
```

In a new terminal, test the finger, and then the password (wait 10 seconds without touching):

```bash
sudo -k; sudo true
```

For admin dialogs, copy the file and add the same two lines to the copy:

```bash
sudo cp /usr/lib/pam.d/polkit-1 /etc/pam.d/polkit-1
sudo nano /etc/pam.d/polkit-1
```

Test with `pkexec true`. If the dialog hangs, delete `/etc/pam.d/polkit-1` again.

Do not add these lines to `system-auth`: that would change every login at once.

## 5. Login screen (optional)

A finger cannot open KWallet, so it will ask for its password later. This needs its own backup:

```bash
sudo cp /etc/pam.d/sddm /root/sddm.pam.bak
sudo nano /etc/pam.d/sddm
```

Then add this above the first `auth` line of `/etc/pam.d/sddm`, and nowhere else:

```
auth  required    pam_shells.so
auth  requisite   pam_nologin.so
auth  requisite   pam_faillock.so preauth
auth  [success=1 default=ignore]  pam_unix.so try_first_pass nodelay
auth  sufficient  pam_fprintd.so max-tries=2 timeout=15
```

Type the password as usual. For the finger, leave the field empty, press Enter (or click the arrow) and touch the sensor within 15 seconds. **The login screen shows no fingerprint icon or message**: the fields only turn grey while it waits. If Enter only wakes the screen, press it once more. A mistyped password first waits up to 15 seconds for a finger. Three failed attempts within 15 minutes, by finger or password, lock the account for 10 minutes, even if a finger login worked in between.

Before you reboot, check that a text console works. First run `echo $XDG_VTNR` in a terminal on your desktop and remember the number: 3 means your desktop is on `Ctrl+Alt+F3`. Then press `Ctrl+Alt+F5`, log in with your password, type `exit`, and go back with your desktop's key.

## Undo

Delete the prints first, while the new driver can still find them. Skip the lines for steps you did not do.

```bash
fprintd-delete $USER
sudo cp /root/sudo.pam.bak /etc/pam.d/sudo
sudo cp /root/sddm.pam.bak /etc/pam.d/sddm
sudo rm /etc/pam.d/polkit-1
sudo systemctl revert fprintd
sudo pacman -S libfprint
```

Answer `y` when pacman asks to remove the other package.

## Updates

This package does not update with the system. Once libfprint ships `elanpress`, run `sudo pacman -S libfprint` and enrol again if needed.

Thanks to Mohammad Nauman, Filip Spanne and the testers in merge request 654, who wrote and tuned the driver.
