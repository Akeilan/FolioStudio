#!/bin/bash
# Publishes the signed BPSS repository (the "site" folder build-suite.sh makes) to the gh-pages
# branch of the suite's repository, which GitHub Pages serves. Each publish is an ordinary commit on
# top of the last: the branch's files are replaced by the new ones, so it only ever serves the
# current packages, and nothing is force-pushed.
#
#   tools/publish.sh <build output folder>      (the folder holding site/)
#
# BPSS_PAGES_REPO names the GitHub repository (default bpss); the address is derived from it.
set -euo pipefail
SITE="$(cd "$1/site" && pwd)"
REPO_NAME="${BPSS_PAGES_REPO:-bpss}"
REMOTE="${BPSS_PAGES_REMOTE:-https://github.com/Akeilan/$REPO_NAME}"
URL="${BPSS_SOURCE:-https://akeilan.github.io/$REPO_NAME/}"
[ -f "$SITE/InRelease" ] && [ -f "$SITE/Packages" ] || { echo "no signed repository in $SITE" >&2; exit 1; }
VER="$(awk '/^Version:/ {print $2; exit}' "$SITE/Release")"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
git clone -q --depth 1 --branch gh-pages "$REMOTE" "$W"
# the new site in place of the old: every file but git's own goes, then the new ones come in
find "$W" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -r "$SITE/." "$W/"
touch "$W/.nojekyll"
{
  echo '<!doctype html><meta charset="utf-8"><title>BPSS packages</title>'
  echo "<p>Basic Productivity Software Suite $VER: package source for Zorin OS, Linux Mint and Ubuntu."
  echo "To add it and install everything:</p><pre>"
  echo "sudo curl -fsSL -o /usr/share/keyrings/bpss-archive-keyring.gpg ${URL}bpss-archive-keyring.gpg"
  echo "echo \"deb [signed-by=/usr/share/keyrings/bpss-archive-keyring.gpg] $URL ./\" | sudo tee /etc/apt/sources.list.d/bpss.list"
  echo "sudo apt update"
  echo "sudo apt install bpss</pre><p>Packages:</p><ul>"
  for f in "$W"/*.deb; do b="$(basename "$f")"; echo "<li>$b</li>"; done
  echo "</ul>"
} > "$W/index.html"
cd "$W"
git add -A
git -c user.name="BPSS contributors" -c user.email=bpss@localhost commit -qm "BPSS $VER packages

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01L7oDhePMuTSzKAPokorihB"
timeout 900 git push -q "$REMOTE" HEAD:refs/heads/gh-pages
echo "Published BPSS $VER at $URL: $(git ls-remote "$REMOTE" gh-pages | cut -c1-12)"
