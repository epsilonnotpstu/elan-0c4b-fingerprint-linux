#!/usr/bin/env bash
# Fetch the pinned libfprint commit and build it into src/build, for
# fp-test.sh. Nothing is installed. Run it as your normal user.
#
# Needs: base-devel git meson glib2-devel gobject-introspection libgusb
#        libgudev pixman openssl
set -euo pipefail

here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
commit=$(sed -n 's/^_commit=//p' "$here/pkg/PKGBUILD")
[ -n "$commit" ] || { echo "ERROR: no _commit in pkg/PKGBUILD" >&2; exit 1; }

mkdir -p "$here/src"
cd "$here/src"
[ -d libfprint/.git ] || git clone https://gitlab.freedesktop.org/libfprint/libfprint.git
git -C libfprint cat-file -e "$commit^{commit}" 2>/dev/null ||
  git -C libfprint fetch origin "$commit" ||
  git -C libfprint fetch origin refs/merge-requests/654/head
git -C libfprint checkout --quiet --detach "$commit"
[ -f build/build.ninja ] || meson setup build libfprint -Ddrivers=all -Ddoc=false -Dinstalled-tests=false
meson compile -C build
echo "Built. Next: scripts/fp-test.sh enroll right-index-finger"
