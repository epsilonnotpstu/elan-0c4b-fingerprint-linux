#!/usr/bin/env bash
# Try the new fingerprint driver WITHOUT installing it. Run build.sh first.
#
#   fp-test.sh enroll FINGER          enrol one finger (40 touches), for example
#                                     right-middle-finger or right-index-finger
#   fp-test.sh verify                 one normal check at the cutoff of 0.87
#   fp-test.sh score LABEL [COUNT]    record match scores for COUNT touches
#   fp-test.sh others                 the other nine fingers, 10 touches each
#   fp-test.sh report                 summary of all recorded scores
#
# enroll deletes the prints you enrolled before.
#
# LABEL starts with "genuine" for the enrolled finger: genuine, genuine-tilted,
# genuine-wet. Anything else (left-thumb, friend1 ...) must be rejected.
#
# Run it as your normal user; it asks for the sudo password itself. fprintd
# runs from the build folder only while this script runs. No fingerprint
# images are written to the logs.
set -euo pipefail

here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
lib=$here/src/build/libfprint
logs=$here/logs
scores=$logs/scores.csv
finger=$(cat "$logs/finger" 2>/dev/null || true)   # set by enroll
cutoff=${FP_CUTOFF:-0.87}
daemon_pid=
log=

die() { echo "ERROR: $*" >&2; exit 1; }

stop_daemon() {
  [ -n "$daemon_pid" ] && sudo kill "$daemon_pid" 2>/dev/null || true
  daemon_pid=
}

start_daemon() { # $1: extra environment setting, may be empty
  [ "$(id -u)" -ne 0 ] || die "run this as your normal user, not with sudo"
  [ -n "$finger" ] || die "enrol a finger first"
  [ -e "$lib/libfprint-2.so.2" ] || die "library not built, run scripts/build.sh first"
  mkdir -p "$logs"
  chmod 700 "$logs"
  log=$logs/fprintd-$(date +%Y%m%d-%H%M%S).log
  sudo -v
  sudo systemctl stop fprintd.service
  trap stop_daemon EXIT
  sudo env LC_ALL=C LD_LIBRARY_PATH="$lib" STATE_DIRECTORY=/var/lib/fprint \
    G_MESSAGES_DEBUG=all ${1:+"$1"} \
    sh -c 'echo "PID $$"; exec /usr/lib/fprintd -t' >"$log" 2>&1 &
  for _ in $(seq 50); do
    grep -q "D-Bus service launched" "$log" && break
    sleep 0.1
  done
  daemon_pid=$(sed -n 's/^PID //p' "$log" | head -1)
  grep -q "D-Bus service launched" "$log" || die "fprintd did not start, see $log"
}

# The threshold of 1.5 used while recording can never be reached: nothing
# matches, and every score is a full search.
record() { # $1 label, $2 count
  local n=0 before after s
  [ -e "$scores" ] || echo "time,label,score" >"$scores"
  echo "Enrolled finger: $finger. Recording $2 touches as '$1'."
  while [ "$n" -lt "$2" ]; do
    before=$(grep -c "verify: best" "$log" || true)
    echo "[$((n + 1))/$2] touch"
    fprintd-verify -f "$finger" >/dev/null 2>&1 || true
    after=$(grep -c "verify: best" "$log" || true)
    if [ "$after" -le "$before" ]; then
      echo "   no usable touch, once more (Ctrl+C to stop)"
      sleep 1
      continue
    fi
    s=$(grep "verify: best" "$log" | tail -1 | sed -E 's/.*best ([-0-9.]+).*/\1/')
    echo "$(date +%FT%T),$1,$s" >>"$scores"
    echo "   score $s   -> LIFT"
    n=$((n + 1))
    sleep 1
  done
}

case ${1:-} in
enroll)
  finger=${2:-}
  [[ $finger =~ ^(left|right)-(thumb|index-finger|middle-finger|ring-finger|little-finger)$ ]] ||
    die "say which finger, for example: enroll right-middle-finger"
  start_daemon ""
  echo
  echo "Enrolling your ${finger^^}, 40 touches. This replaces your earlier prints."
  echo "REST the finger lightly, then LIFT it right off when told. Do not swipe."
  echo "If the sensor is in the power button, do not press the button."
  echo "Hold the hand the way you will when you log in."
  echo
  fprintd-delete "$USER" >/dev/null 2>&1 || true
  echo "$finger" >"$logs/finger"
  # scores belong to one enrolment, never mix them
  [ ! -e "$scores" ] || mv "$scores" "$logs/scores-before-$(date +%Y%m%d-%H%M%S).csv"
  echo " 1/40 centre"
  stdbuf -oL fprintd-enroll -f "$finger" | awk '
    BEGIN { split("centre,a little up,a little down,a little left,a little right", p, ",") }
    function hint(i) {
      return p[(i - 1) % 5 + 1] (i > 30 ? ", finger turned slightly RIGHT" : i > 20 ? ", finger turned slightly LEFT" : "")
    }
    /stage-passed/ { n++; if (n < 40) printf "   ok, LIFT.  %2d/40 %s\n", n + 1, hint(n + 1); fflush(); next }
    /Enroll result/ && !/completed/ { sub(/.*: /, ""); printf "   %s, LIFT and repeat %d/40 %s\n", $0, n + 1, hint(n + 1); fflush(); next }
    { print; fflush() }'
  echo "touches started without lifting: $(grep -c "reusing the last one" "$log" || true)"
  grep -oE "enrolment complete: [0-9]+ images" "$log" || true
  echo "Log: $log"
  ;;
verify)
  start_daemon "FP_ELANPRESS_THRESHOLD=$cutoff"
  fprintd-verify -f "$finger" || true
  grep -E "verify: best|identify: best" "$log" | tail -1 || true
  echo "Log: $log"
  ;;
score)
  label=${2:-}
  count=${3:-10}
  [[ $label =~ ^[a-z0-9-]+$ ]] || die "LABEL: lower-case letters, digits and - only"
  [[ $count =~ ^[0-9]+$ ]] || die "COUNT must be a number"
  start_daemon FP_ELANPRESS_THRESHOLD=1.5
  record "$label" "$count"
  ;;
others)
  start_daemon FP_ELANPRESS_THRESHOLD=1.5
  for l in {right,left}-{thumb,index,middle,ring,little}; do
    [ "$l" = "${finger%-finger}" ] && continue
    echo
    read -rp "Next finger: ${l^^}. Press Enter when ready. " _
    record "$l" 10
  done
  ;;
report)
  [ -e "$scores" ] || die "no scores yet"
  awk -F, -v c="$cutoff" '
    NR == 1 { next }
    {
      k = ($2 ~ /^genuine/) ? "genuine" : "impostor"
      n[k]++; if ($3 >= c) acc[k]++
      if (!(k in lo) || $3 < lo[k]) lo[k] = $3
      if (!(k in hi) || $3 > hi[k]) hi[k] = $3
      ln[$2]++; if ($3 >= c) la[$2]++; if (!($2 in lh) || $3 > lh[$2]) lh[$2] = $3
    }
    END {
      printf "cutoff %.2f\n", c
      for (k in n)
        printf "%-9s touches %d  accepted %d (%.0f%%)  scores %.3f to %.3f\n",
               k, n[k], acc[k], 100 * acc[k] / n[k], lo[k], hi[k]
      print "per label: touches, accepted, best score"
      for (l in ln) printf "  %-16s %3d %3d  %.3f\n", l, ln[l], la[l], lh[l]
      if (ln["genuine"] < 30 || ln["genuine-tilted"] < 10 || n["impostor"] < 130)
        print "GATE: not decided, needs 30 genuine, 10 genuine-tilted, 130 impostor"
      else if (acc["impostor"] == 0 && hi["impostor"] < c - 0.03 &&
               la["genuine"] + la["genuine-tilted"] >= 0.8 * (ln["genuine"] + ln["genuine-tilted"]))
        print "GATE: PASS"
      else
        print "GATE: FAIL, do not enable logins at this cutoff"
      if (n["impostor"] && !acc["impostor"])
        printf "0 of %d wrong touches accepted: true rate may still be up to about %.1f%%\n",
               n["impostor"], 300 / n["impostor"]
    }' "$scores"
  ;;
*)
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
  ;;
esac
