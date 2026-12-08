#!/bin/bash
# Builds the Basic Productivity Software Suite installer: one file that installs every app through
# a local apt repository, so later versions arrive through the normal Software Updater.
#
#   packaging/build-suite.sh <folder with the app .debs> [output folder]
#
# Makes bpss_<ver>_all.deb (depends on every app), a signed apt repository holding the newest .deb
# of each package, and bpss-<ver>-installer.run around it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEBS="$(cd "$1" && pwd)"
OUT="$(mkdir -p "${2:-$HERE/out}" && cd "${2:-$HERE/out}" && pwd)"
VERSION="$(cat "$HERE/VERSION")"
KEYHOME="${BPSS_KEYS:-$HOME/.bpss-signing}"
KEYNAME="BPSS Archive"
# the online package source the installer points apt at (tools/publish.sh puts the repository there)
SOURCE_URL="${BPSS_SOURCE:-https://akeilan.github.io/${BPSS_PAGES_REPO:-bpss}/}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

newest() {   # newest .deb of a package in $DEBS
  local best="" bv=""
  for f in "$DEBS"/"$1"_*_*.deb; do
    [ -f "$f" ] || continue
    local v; v="$(dpkg-deb -f "$f" Version)"
    if [ -z "$bv" ] || dpkg --compare-versions "$v" gt "$bv"; then best="$f"; bv="$v"; fi
  done
  echo "$best"
}

REPO="$WORK/payload/repo"
mkdir -p "$REPO"
DEPENDS=()
for p in bpss-fonts bpss-writer bpss-sheet bpss-slides bpss-paint bpss-model bpss-music bpss-video; do
  f="$(newest $p)"
  [ -n "$f" ] || { echo "missing $p in $DEBS" >&2; exit 1; }
  cp "$f" "$REPO/"
  DEPENDS+=("$p (>= $(dpkg-deb -f "$f" Version))")
  echo "  $(basename "$f")"
done

# ---- the suite package: depends on every app; cleans up its package source when purged
M="$WORK/meta"
mkdir -p "$M/DEBIAN" "$M/usr/share/doc/bpss"
DEP="$(IFS=,; echo "${DEPENDS[*]}" | sed 's/,/, /g')"
cat > "$M/DEBIAN/control" <<CTL
Package: bpss
Version: $VERSION
Section: metapackages
Priority: optional
Architecture: all
Maintainer: BPSS contributors
Depends: $DEP
Conflicts: folio-studio, folio-suite
Replaces: folio-studio, folio-suite
Description: Basic Productivity Software Suite
 Installs the suite's apps together: Word Processor, Spreadsheet,
 Presentations, Paint, 3D Modeler, Music Player and Video Editor.
 Updates come from the suite's package source through the normal
 Software Updater.
CTL
cp "$HERE/README.md" "$HERE/LICENSE" "$M/usr/share/doc/bpss/"
cat > "$M/DEBIAN/postrm" <<'SH'
#!/bin/sh
set -e
if [ "$1" = purge ]; then
  rm -f /etc/apt/sources.list.d/bpss.list /usr/share/keyrings/bpss-archive-keyring.gpg \
        /usr/share/keyrings/bpss-local-keyring.gpg
  rm -rf /var/lib/bpss
fi
SH
chmod 755 "$M/DEBIAN/postrm"
dpkg-deb --root-owner-group --build -Zxz "$M" "$REPO/bpss_${VERSION}_all.deb" >/dev/null
cp "$REPO/bpss_${VERSION}_all.deb" "$OUT/"
echo "  bpss_${VERSION}_all.deb"

# ---- the repository index, signed
( cd "$REPO" && dpkg-scanpackages --multiversion . /dev/null 2>/dev/null > Packages && gzip -9kn Packages )
python3 - "$REPO" "$VERSION" <<'PY'
import hashlib, os, sys, time
repo, ver = sys.argv[1], sys.argv[2]
files = ["Packages", "Packages.gz"]
lines = ["Origin: BPSS", "Label: Basic Productivity Software Suite", "Suite: stable", "Version: " + ver,
         "Date: " + time.strftime("%a, %d %b %Y %H:%M:%S UTC", time.gmtime()),
         "Architectures: amd64 all", "Description: Basic Productivity Software Suite packages"]
for algo, name in (("md5", "MD5Sum"), ("sha256", "SHA256")):
    lines.append(name + ":")
    for f in files:
        d = open(os.path.join(repo, f), "rb").read()
        lines.append(" %s %d %s" % (hashlib.new(algo, d).hexdigest(), len(d), f))
open(os.path.join(repo, "Release"), "w").write("\n".join(lines) + "\n")
PY
mkdir -p "$KEYHOME"; chmod 700 "$KEYHOME"
export GNUPGHOME="$KEYHOME"
if ! gpg --batch --list-secret-keys "Basic Productivity Software Suite" >/dev/null 2>&1; then
  gpg --batch --passphrase '' --quick-gen-key "Basic Productivity Software Suite Archive" ed25519 sign never >/dev/null 2>&1
fi
gpg --batch --yes --local-user "Basic Productivity Software Suite" --clearsign -o "$REPO/InRelease" "$REPO/Release"
gpg --batch --yes --local-user "Basic Productivity Software Suite" -abs -o "$REPO/Release.gpg" "$REPO/Release"
gpg --batch --export "Basic Productivity Software Suite" > "$WORK/payload/bpss-archive-keyring.gpg"
echo "$SOURCE_URL" > "$WORK/payload/source-url"
# the same signed repository, for tools/publish.sh
rm -rf "$OUT/site"; cp -r "$REPO" "$OUT/site"
cp "$WORK/payload/bpss-archive-keyring.gpg" "$OUT/site/"   # the public key, for adding the source by hand
cp "$HERE/packaging/install.sh" "$WORK/payload/install.sh"
chmod 755 "$WORK/payload/install.sh"

# ---- one file: a script with the repository after it
RUN="$OUT/bpss-${VERSION}-installer.run"
{
  cat <<'HEAD'
#!/bin/sh
# Basic Productivity Software Suite installer. Run: sh bpss-*-installer.run   (asks for your password)
#   --remove      take Basic Productivity Software Suite off again
#   --repo-only   set up the package source without installing (the Software Updater
#                 then offers the new versions)
#   --old-formats also install LibreOffice's converter for old file formats (not needed otherwise)
set -e
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
LINE=$(awk '/^__PAYLOAD__$/ {print NR + 1; exit 0}' "$0")
tail -n +"$LINE" "$0" | tar -xz -C "$TMP"
if [ "$(id -u)" -ne 0 ]; then
  if command -v pkexec >/dev/null 2>&1 && [ -n "$DISPLAY$WAYLAND_DISPLAY" ]; then exec pkexec sh "$TMP/install.sh" "$@"; fi
  exec sudo sh "$TMP/install.sh" "$@"
fi
sh "$TMP/install.sh" "$@"
exit $?
__PAYLOAD__
HEAD
  tar -czf - -C "$WORK/payload" .
} > "$RUN"
chmod 755 "$RUN"
echo "Built $RUN"
