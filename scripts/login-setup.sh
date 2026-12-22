#!/usr/bin/env bash
# Turn on fingerprint login, one service at a time. Run with sudo.
#
#   login-setup.sh install      snapshot, backup, then install the driver
#   login-setup.sh backup       only copy the current settings
#   login-setup.sh sudo         finger for sudo
#   login-setup.sh polkit       finger for admin dialogs
#   login-setup.sh sddm         finger at the login screen, autologin off
#   login-setup.sh enroll-rule  adding a finger needs an administrator
#   login-setup.sh status       show what is on
#   login-setup.sh rollback     take the login changes out again
#
# system-auth, system-login, su, login (TTY) and sshd are never changed.
# Build the package first: see README.md.
set -euo pipefail

here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
R=${FP_ROOT:-}                       # only for testing on a copy of /etc
backup=$R/root/fingerprint-setup-backup
marker="fingerprint-setup begin"
files=(etc/pam.d/sudo etc/pam.d/polkit-1 etc/pam.d/sddm
       etc/sddm.conf.d/kde_settings.conf
       etc/polkit-1/rules.d/50-fprint-enroll.rules
       etc/systemd/system/fprintd.service.d/elanpress.conf)

tmp=
trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT

die() { echo "ERROR: $*" >&2; exit 1; }
[ -n "$R" ] || [ "$(id -u)" -eq 0 ] || die "run with sudo"

need_ready() {
  [ -e "$backup/.done" ] || die "run 'backup' first"
  [ -n "$R" ] && return
  pacman -Q libfprint-elanpress-mr654 >/dev/null 2>&1 || die "driver package is not installed"
  [ -n "${SUDO_USER:-}" ] || die "run with sudo from your own account"
  fprintd-list "$SUDO_USER" 2>/dev/null | grep -- "- #" >/dev/null || die "no finger enrolled for $SUDO_USER"
}

# take our block out of a PAM file again, keeping any other change made since
strip() {
  tmp=$(mktemp "$1.XXXXXX")
  sed '/^# fingerprint-setup begin$/,/^# fingerprint-setup end$/d' "$1" >"$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$1"
  tmp=
}

# put a snippet in front of the first auth line of a PAM file
insert() { # $1 source file, $2 target, $3 snippet
  if [ -e "$2" ] && grep -q "$marker" "$2"; then echo "already on: $2"; return; fi
  tmp=$(mktemp "$2.XXXXXX")
  awk -v s="$3" '!done && /^-?auth[ \t]/ { while ((getline l < s) > 0) print l; done = 1 } { print }' "$1" >"$tmp"
  if ! grep -q "$marker" "$tmp" || [ -n "$(diff "$1" "$tmp" | grep '^<' || true)" ]; then
    rm -f "$tmp"; die "unexpected layout in $1, nothing changed"
  fi
  chmod 644 "$tmp"
  mv "$tmp" "$2"
  tmp=
  echo "on: $2"
}

do_backup() {
  [ -e "$backup/.done" ] && { echo "backup already exists: $backup"; return; }
  install -d -m 700 "$backup"
  for f in "${files[@]}"; do
    if [ -e "$R/$f" ]; then
      install -d "$backup/$(dirname "$f")"; cp -a "$R/$f" "$backup/$f"
    fi
  done
  cp -a "$R/etc/pam.d" "$backup/pam.d-full"
  touch "$backup/.done"
  echo "saved in $backup"
}

case ${1:-} in
backup) do_backup ;;
install)
  pkgs=("$here"/pkg/libfprint-elanpress-mr654-[0-9]*-x86_64.pkg.tar.zst)
  [ ${#pkgs[@]} -eq 1 ] && [ -e "${pkgs[0]}" ] || die "expected exactly one package in $here/pkg"
  if [ -z "$R" ]; then
    grep -qsx "PRODUCT=4f3/c4b/.*" /sys/bus/usb/devices/*/uevent ||
      die "no 04f3:0c4b sensor found; the match cutoff here was only measured on that one"
    if ! timeshift --create --comments "before fingerprint setup"; then
      read -rp "No Timeshift snapshot was made. Continue without one? [y/N] " a
      [ "$a" = y ] || exit 1
    fi
  fi
  do_backup
  if [ -z "$R" ]; then
    echo "pacman will ask to remove libfprint: answer y"
    pacman -U "${pkgs[0]}"
  fi
  d=$R/etc/systemd/system/fprintd.service.d
  install -d "$d"
  install -m 644 "$here/pam/elanpress.conf" "$d/elanpress.conf"
  if [ -z "$R" ]; then
    systemctl daemon-reload
    systemctl stop fprintd.service
  fi
  echo "installed, match cutoff: $(sed -n 's/^Environment=//p' "$d/elanpress.conf")"
  ;;
sudo)   need_ready; insert "$R/etc/pam.d/sudo" "$R/etc/pam.d/sudo" "$here/pam/sudo.snippet" ;;
polkit)
  need_ready
  src=$R/etc/pam.d/polkit-1; [ -e "$src" ] || src=$R/usr/lib/pam.d/polkit-1
  insert "$src" "$R/etc/pam.d/polkit-1" "$here/pam/polkit-1.snippet"
  ;;
sddm)
  need_ready
  [ -e "$R/etc/pam.d/sddm" ] || die "SDDM is not installed here"
  insert "$R/etc/pam.d/sddm" "$R/etc/pam.d/sddm" "$here/pam/sddm.snippet"
  c=$R/etc/sddm.conf.d/kde_settings.conf
  if [ -e "$c" ]; then
    sed -i '/^\[Autologin\]/,/^\[/ s/^User=.*/User=/' "$c"
    echo "autologin off: $c"
  fi
  if grep -Hs '^User=.' "$R/etc/sddm.conf" "$R"/etc/sddm.conf.d/*.conf; then
    echo "WARNING: autologin is still set in the file above, clear that User= line yourself"
  fi
  ;;
enroll-rule)
  need_ready
  install -m 644 "$here/pam/50-fprint-enroll.rules" "$R/etc/polkit-1/rules.d/"
  echo "on: enrolling needs an administrator"
  ;;
status)
  for f in "${files[@]:0:3}"; do
    if grep -qs "$marker" "$R/$f"; then echo "on   $f"; else echo "off  $f"; fi
  done
  grep -H "^User=" "$R/etc/sddm.conf.d/kde_settings.conf" || true
  ;;
rollback)
  [ -e "$backup/.done" ] || die "no backup in $backup"
  for f in "${files[@]:0:3}"; do
    if [ -e "$R/$f" ] && grep -q "$marker" "$R/$f"; then strip "$R/$f"; fi
  done
  # our copy of polkit-1 goes, unless there was one before or it was changed
  p=etc/pam.d/polkit-1
  if [ ! -e "$backup/$p" ] && cmp -s "$R/$p" "$R/usr/lib/pam.d/polkit-1"; then rm -f "$R/$p"; fi
  c=etc/sddm.conf.d/kde_settings.conf
  u=$(sed -n '/^\[Autologin\]/,/^\[/ s/^User=//p' "$backup/$c" 2>/dev/null | head -1 || true)
  if [ -e "$R/$c" ] && [[ $u =~ ^[a-zA-Z0-9_.-]+$ ]]; then
    sed -i "/^\[Autologin\]/,/^\[/ s/^User=\$/User=$u/" "$R/$c"
    echo "autologin is on again for $u"
  fi
  rule=etc/polkit-1/rules.d/50-fprint-enroll.rules
  if cmp -s "$R/$rule" "$here/pam/50-fprint-enroll.rules"; then rm -f "$R/$rule"; fi
  mv "$backup" "$backup.$(date +%Y%m%d-%H%M%S)"
  echo "The login settings are back. The KDE lock screen still accepts the finger"
  echo "until you also run these, in this order:"
  echo "  fprintd-delete ${SUDO_USER:-YOUR-USER}"
  echo "  sudo pacman -S libfprint      (answer y to remove the other package)"
  echo "  sudo rm /etc/systemd/system/fprintd.service.d/elanpress.conf"
  ;;
*) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
