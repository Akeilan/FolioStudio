#!/bin/bash
# The test machines used for releases: run-tests.sh (installed apps) inside each root —
# Ubuntu 22.04 (Zorin 17), 22.04 without LibreOffice, 24.04 (Zorin 18).
#   tests/machines.sh [--only LIST] [--quick]      roots: $MACHINES (default the three below)
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${BPSS_SRC:-$(dirname "$HERE")}"
MACHINES="${MACHINES:-/srv/jammy /srv/nolo /srv/noble}"
D="${TEST_DISPLAY:-:94}"
rc=0
for m in $MACHINES; do
  for x in proc dev tmp/.X11-unix; do mkdir -p $m/$x; mountpoint -q $m/$x || mount --bind /$x $m/$x; done
  rm -rf $m/tmp/bpss-src; mkdir -p $m/tmp/bpss-src
  # each app's tests, under the name run-tests.sh looks for (the trees' own folder names vary)
  for pair in bpss-writer:bpss-writer bpss-sheet:bpss-sheet bpss-slides:bpss-slides bpss-model:bpss-model \
              bpss-music:bpss-music bpss-video:bpss-video bpss-paint:bpss-paint; do
    from=${pair%%:*} to=${pair#*:}
    [ -d "$SRC/$from/tests" ] && { mkdir -p $m/tmp/bpss-src/$to; cp -r "$SRC/$from/tests" $m/tmp/bpss-src/$to/; }
  done
  cp -r "$HERE" $m/tmp/bpss-src/bpss
  echo "== $m"
  chroot $m env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root DISPLAY=$D \
    WRITER_SRC=/tmp/bpss-src/bpss-writer SHEET_SRC=/tmp/bpss-src/bpss-sheet SLIDES_SRC=/tmp/bpss-src/bpss-slides \
    MODEL_SRC=/tmp/bpss-src/bpss-model MUSIC_SRC=/tmp/bpss-src/bpss-music VIDEO_SRC=/tmp/bpss-src/bpss-video \
    bash /tmp/bpss-src/bpss/run-tests.sh "$@" || rc=1
done
exit $rc
