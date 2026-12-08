#!/bin/sh
# Installs (or updates) the Basic Productivity Software Suite from the repository next to this
# script. A machine set up for the suite under its earlier name is moved over: the old package
# source, key and on-disk repository are taken away and the old packages are replaced (each new
# package conflicts with the one it replaces). Settings are carried over by each app on first start.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO=/var/lib/bpss
KEY=/usr/share/keyrings/bpss-archive-keyring.gpg
# The on-disk repository gets a keyring of its own, so rotating the archive key never leaves the
# on-disk index unverifiable.
LOCAL_KEY=/usr/share/keyrings/bpss-local-keyring.gpg
LIST=/etc/apt/sources.list.d/bpss.list
# the suite's earlier names: package sources, keys and on-disk repositories to take away
OLD_LISTS="/etc/apt/sources.list.d/folio-studio.list /etc/apt/sources.list.d/folio-suite.list"
OLD_KEYS="/usr/share/keyrings/folio-studio-archive-keyring.gpg /usr/share/keyrings/folio-studio-local-keyring.gpg /usr/share/keyrings/folio-suite-archive-keyring.gpg"
OLD_REPOS="/var/lib/folio-studio /var/lib/folio-suite"
OLD_PACKAGES="folio-studio folio-suite folio-page folio-writer folio-sheet folio-sheets folio-show folio-deliver
              folio-draw folio-gable folio-chord folio-reel folio-fonts folio-post folio-cork"
NEW_PACKAGES="bpss bpss-writer bpss-sheet bpss-slides bpss-paint bpss-model bpss-music bpss-video bpss-fonts"
if [ "$1" = "--remove" ]; then
  for p in $NEW_PACKAGES $OLD_PACKAGES; do
    dpkg -s "$p" >/dev/null 2>&1 && apt-get -y purge "$p" || true
  done
  rm -f "$LIST" "$KEY" "$LOCAL_KEY" $OLD_LISTS $OLD_KEYS
  rm -rf "$REPO" $OLD_REPOS
  apt-get update -qq || true
  echo "The Basic Productivity Software Suite was removed."
  exit 0
fi
# Where updates come from: the online package source (published with each release), so the
# Software Updater offers new versions without another installer. The installer's own copy
# installs this version, so installing works offline too. BPSS_SOURCE overrides the address
# (tests); "local" keeps the on-disk repository only.
SOURCE="${BPSS_SOURCE:-$(cat "$HERE/source-url" 2>/dev/null || echo local)}"
echo "Setting up the package source..."
if ! command -v gpgv >/dev/null 2>&1 && ! command -v gpgv2 >/dev/null 2>&1; then
  echo "The package signature checker (gpgv) is missing: sudo apt install gpgv, then run this again." >&2
  exit 1
fi
# the earlier name's package source goes first, so apt never sees both
rm -f $OLD_LISTS $OLD_KEYS
rm -rf $OLD_REPOS
rm -rf "$REPO.new"
cp -r "$HERE/repo" "$REPO.new"
rm -rf "$REPO"
mv "$REPO.new" "$REPO"
chmod -R a+rX "$REPO"
install -m 644 "$HERE/bpss-archive-keyring.gpg" "$KEY"
install -m 644 "$HERE/bpss-archive-keyring.gpg" "$LOCAL_KEY"
# first this installer's own copy, then (below) the online source
echo "deb [signed-by=$LOCAL_KEY] file:$REPO ./" > "$LIST"
apt-get update -o Dir::Etc::sourcelist="$LIST" -o Dir::Etc::sourceparts="-" -o APT::Get::List-Cleanup="0" -qq
online() {
  [ "$SOURCE" = local ] && return 0
  echo "deb [signed-by=$KEY] $SOURCE ./" > "$LIST"
  if apt-get update --error-on=any -o Dir::Etc::sourcelist="$LIST" -o Dir::Etc::sourceparts="-" -o APT::Get::List-Cleanup="0" -qq; then
    rm -rf "$REPO"; rm -f "$LOCAL_KEY"
    echo "Updates now come from $SOURCE through the Software Updater."
  else
    # offline: keep the local copy as well, so apt still finds what is installed
    { echo "deb [signed-by=$KEY] $SOURCE ./"; echo "deb [signed-by=$LOCAL_KEY] file:$REPO ./"; } > "$LIST"
    echo "Couldn't reach $SOURCE now; the Software Updater will use it once you're online." >&2
  fi
}
if [ "$1" = "--repo-only" ]; then
  online
  echo "Package source set up; the Software Updater will offer the new versions."
  exit 0
fi
echo "Installing..."
# X2-03: no LibreOffice unless asked for. The apps read and write their own formats natively;
# --old-formats adds LibreOffice's converter (no window of its own) for files the apps don't
# read themselves.
EXTRA=""
for a in "$@"; do
  [ "$a" = "--old-formats" ] && EXTRA="libreoffice-writer-nogui libreoffice-calc-nogui libreoffice-impress-nogui"
done
DEBIAN_FRONTEND=noninteractive apt-get install -y -o APT::Install-Suggests=0 bpss $EXTRA
# whatever of the earlier names is still installed (discontinued apps, the old metapackage)
LEFT=""
for p in $OLD_PACKAGES; do
  dpkg -s "$p" 2>/dev/null | grep -q '^Status: install ok installed' && LEFT="$LEFT $p"
done
[ -z "$LEFT" ] || DEBIAN_FRONTEND=noninteractive apt-get -y purge $LEFT >/dev/null
online
echo "Installed: Word Processor, Spreadsheet, Presentations, Paint, 3D Modeler, Music Player and Video Editor are in the app menu."
