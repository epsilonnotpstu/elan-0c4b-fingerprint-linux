#!/usr/bin/env bash
# Run login-setup.sh on a throw-away copy of the PAM files. No root needed,
# and nothing on the system is changed.
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export FP_ROOT=$T/r
run() { "$here/scripts/login-setup.sh" "$1" >/dev/null; }
fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$FP_ROOT"/{root,etc/pam.d,usr/lib/pam.d,etc/sddm.conf.d,etc/polkit-1/rules.d,etc/systemd/system}
printf '#%%PAM-1.0\nauth\t\tinclude\t\tsystem-auth\naccount\t\tinclude\t\tsystem-auth\n' >"$FP_ROOT/etc/pam.d/sudo"
printf '#%%PAM-1.0\n\nauth       include      system-auth\n' >"$FP_ROOT/usr/lib/pam.d/polkit-1"
printf '#%%PAM-1.0\n\nauth\t\tinclude\t\tsystem-login\nauth\t\toptional\tpam_kwallet5.so\n' >"$FP_ROOT/etc/pam.d/sddm"
printf '[Autologin]\nSession=plasma\nUser=someone\n\n[Theme]\nCurrent=breath\n' >"$FP_ROOT/etc/sddm.conf.d/kde_settings.conf"
cp -a "$FP_ROOT/etc" "$T/orig"

run sudo 2>/dev/null && fail "sudo step ran without a backup"
run backup
for s in sudo polkit sddm enroll-rule sudo; do run "$s"; done
for f in sudo polkit-1 sddm; do
  [ "$(grep -c "fingerprint-setup begin" "$FP_ROOT/etc/pam.d/$f")" = 1 ] || fail "$f not set exactly once"
  [ "$(stat -c %a "$FP_ROOT/etc/pam.d/$f")" = 644 ] || fail "$f mode"
done
grep -qx "User=" "$FP_ROOT/etc/sddm.conf.d/kde_settings.conf" || fail "autologin still on"
grep -qx "Current=breath" "$FP_ROOT/etc/sddm.conf.d/kde_settings.conf" || fail "theme lost"
run rollback
diff -r "$T/orig" "$FP_ROOT/etc" || fail "rollback is not exact"

# changes made after the setup must survive a rollback
run backup; run sudo; run polkit; run sddm
echo '# added later' >>"$FP_ROOT/etc/pam.d/sudo"
echo 'Font=Noto' >>"$FP_ROOT/etc/sddm.conf.d/kde_settings.conf"
run rollback
grep -qx '# added later' "$FP_ROOT/etc/pam.d/sudo" || fail "rollback lost a later PAM change"
grep -q "fingerprint-setup" "$FP_ROOT/etc/pam.d/sudo" && fail "rollback left our lines"
grep -qx 'Font=Noto' "$FP_ROOT/etc/sddm.conf.d/kde_settings.conf" || fail "rollback lost a later SDDM change"
grep -qx 'User=someone' "$FP_ROOT/etc/sddm.conf.d/kde_settings.conf" || fail "autologin not restored"
[ ! -e "$FP_ROOT/etc/pam.d/polkit-1" ] || fail "polkit-1 left behind"

run backup
echo garbage >"$FP_ROOT/etc/pam.d/sudo"
run sudo 2>/dev/null && fail "accepted a broken PAM file"
[ "$(cat "$FP_ROOT/etc/pam.d/sudo")" = garbage ] || fail "touched a broken PAM file"
[ "$(find "$FP_ROOT/etc/pam.d" -type f | wc -l)" = 2 ] || fail "temporary file left behind"
echo "all login-setup tests passed"
