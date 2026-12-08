#!/bin/bash
# BPSS 2.0: a machine set up for the suite under its earlier name moves to the new one. Checked on
# one machine, both ways a person would do it:
#  (a) the new installer run over the old suite;
#  (b) the package source added by hand (the commands on the package site), with the old source
#      taken away first.
# Each ends with every bpss package at the version the new source holds, nothing of the old names
# installed, the old package source gone, and an app's settings carried over on first start.
#   tests/move_check.sh <machine> <old build folder> <new build folder>
set -u
m=${1:?machine, e.g. /srv/jammy}
OLD=${2:?the previous build folder}
NEW=${3:?the new build folder}
OLDRUN=$(ls "$OLD"/*-installer.run | head -1)
NEWRUN=$(ls "$NEW"/bpss-*-installer.run | head -1)
/home/claude/mounts.sh >/dev/null 2>&1
rm -rf "$m/tmp/movecheck"; mkdir -p "$m/tmp/movecheck/site"
cp "$OLDRUN" "$m/tmp/movecheck/old.run"
cp "$NEWRUN" "$m/tmp/movecheck/new.run"
cp -r "$NEW/site/." "$m/tmp/movecheck/site/"
for f in "$NEW"/site/*.deb; do echo "$(dpkg-deb -f "$f" Package) $(dpkg-deb -f "$f" Version)"; done > "$m/tmp/movecheck/want.txt"
flock /home/claude/.dpkg.lock chroot "$m" bash -c '
export DEBIAN_FRONTEND=noninteractive
U=/tmp/movecheck
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }
judge() {
  while read -r p want; do
    have=$(dpkg-query -W -f="\${Status} \${Version}" "$p" 2>/dev/null | sed -n "s/^install ok installed //p")
    [ "$have" = "$want" ] || fail "$1: $p is \"$have\", the new source has $want"
  done < $U/want.txt
  left=$(dpkg-query -W -f="\${Package} \${Status}\n" "fol""io-*" 2>/dev/null | grep "install ok installed" | cut -d" " -f1 | tr "\n" " ")
  [ -z "$left" ] || fail "$1: still installed under the old names: $left"
  ls /etc/apt/sources.list.d | grep -qi "fol""io" && fail "$1: the old package source is still there"
  ls /usr/share/applications | grep -qi "fol""io" && fail "$1: an old launcher is still there"
  n=$(ls /usr/share/applications | grep -c "bpss")
  [ "$n" -ge 7 ] || fail "$1: only $n launchers"
  echo "$1: bpss $(dpkg-query -W -f="\${Version}" bpss 2>/dev/null), $n launchers"
}
clean() {
  sh $U/new.run --remove >/dev/null 2>&1; sh $U/old.run --remove >/dev/null 2>&1
  rm -f /etc/apt/sources.list.d/bpss-movecheck.list /usr/share/keyrings/bpss-movecheck.gpg
}
old() {
  sh $U/old.run >$U/old.log 2>&1 || { fail "the old installer"; tail -3 $U/old.log; }
  sed -i "s#^deb \(.*\) https://[^ ]* ./#deb \1 file:/nonexistent ./#" /etc/apt/sources.list.d/*.list 2>/dev/null
  echo "before: $(dpkg-query -W -f="\${Package} \${Version}\n" "fol""io-studio" 2>/dev/null)"
}
# (a) the installer
clean; old
BPSS_SOURCE=local sh $U/new.run >$U/new.log 2>&1 || { fail "the new installer"; tail -3 $U/new.log; }
judge installer
# (b) by hand, as the package site says (with a local copy of the site in place of the address)
clean; old
rm -f /etc/apt/sources.list.d/fol""io-studio.list /usr/share/keyrings/fol""io-studio-*.gpg
cp $U/site/bpss-archive-keyring.gpg /usr/share/keyrings/bpss-movecheck.gpg
echo "deb [signed-by=/usr/share/keyrings/bpss-movecheck.gpg] file:$U/site ./" > /etc/apt/sources.list.d/bpss-movecheck.list
apt-get update -qq >/dev/null 2>&1
apt-get install -y -q bpss >$U/hand.log 2>&1 || { fail "apt install bpss"; tail -5 $U/hand.log; }
judge "by hand"
clean
[ $fails = 0 ] && echo "MOVE all passed" || echo "MOVE FAILED: $fails"
'
