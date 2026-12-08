#!/bin/bash
# X2-02: the code the GTK apps share lives once, in this repository's shared/ (and the theme
# checker in tests/). This copies it into each app's tree; --check only reports copies that differ.
#   sync_shared.sh [--check]     app trees default to the bpss-* folders next to this repository
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="${BPSS_SRC:-$(dirname "$HERE")}"
CHECK=0; [ "$1" = "--check" ] && CHECK=1
# shared file -> where it goes in each app
declare -A RIBBON=(
  [bpss-writer]=app/bpss_writer/ribbon.py
  [bpss-sheet]=app/bpss_sheet/ribbon.py
  [bpss-slides]=app/bpss_slides/ribbon.py
  [bpss-video]=app/bpss_video/ribbon.py
)
declare -A PKG=(
  [bpss-writer]=app/bpss_writer
  [bpss-sheet]=app/bpss_sheet
  [bpss-slides]=app/bpss_slides
  [bpss-music]=app/bpss_music
  [bpss-video]=app/bpss_video
)
bad=0
put() {  # src dst
  if [ $CHECK = 1 ]; then
    if ! cmp -s "$1" "$2"; then echo "differs: $2"; bad=1; fi
  else
    cp "$1" "$2"
  fi
}
for app in "${!RIBBON[@]}"; do
  [ -d "$ROOT/$app" ] && put "$HERE/shared/ribbon.py" "$ROOT/$app/${RIBBON[$app]}"
done
# K3-08: Cork diagrams inside documents
for app in bpss-writer bpss-sheet bpss-slides; do
  [ -d "$ROOT/$app" ] && put "$HERE/shared/corkembed.py" "$ROOT/$app/${PKG[$app]}/corkembed.py"
done
# X3-03: KeyTips, ScreenTips and light/dark detection, one copy for the apps that share the ribbon
for app in bpss-writer bpss-sheet bpss-slides bpss-video; do
  [ -d "$ROOT/$app" ] || continue
  put "$HERE/shared/keytips.py" "$ROOT/$app/${PKG[$app]}/keytips.py"
  put "$HERE/shared/screentips.py" "$ROOT/$app/${PKG[$app]}/screentips.py"
done
for app in bpss-sheet bpss-slides bpss-music bpss-video; do
  [ -d "$ROOT/$app" ] || continue
  put "$HERE/shared/appearance.py" "$ROOT/$app/${PKG[$app]}/appearance.py"
done
for app in "${!PKG[@]}"; do
  [ -d "$ROOT/$app" ] || continue
  put "$HERE/shared/bpss_os.py" "$ROOT/$app/${PKG[$app]}/bpss_os.py"
  put "$HERE/shared/fontfix.py" "$ROOT/$app/${PKG[$app]}/fontfix.py"
  [ -f "$ROOT/$app/tests/themecheck.py" ] && put "$HERE/tests/themecheck.py" "$ROOT/$app/tests/themecheck.py"
done
if [ $CHECK = 1 ]; then
  [ $bad = 0 ] && echo "shared code: every app has the current copy"
  exit $bad
fi
echo "shared code copied into the apps"
