#!/bin/bash
# Folio Studio on Fedora (KDE Plasma or any other desktop).
#
# Installs the Folio apps from Folio Studio's package site on GitHub, together with what they
# need from Fedora, and from RPM Fusion for video (Reel's MP4 export needs its x264 encoder).
# The packages are checked against Folio Studio's signing key before anything is installed.
#
#   bash install-folio-fedora.sh               install, or update to the newest release
#   bash install-folio-fedora.sh --check       only report what works and what is missing
#   bash install-folio-fedora.sh --uninstall   remove the apps (Fedora's packages stay)
#
# Options: --yes (no questions; RPM Fusion is enabled), --no-rpmfusion (leave RPM Fusion off)
set -euo pipefail

SITE="${FOLIO_SITE:-https://akeilan.github.io/FolioStudio}"
FPR=144FA019D5FDF4C6BA95E8FCFA624D5272B07F1D        # Folio Studio's signing key
ROOT="${FOLIO_ROOT:-/}"                              # (tests install elsewhere)
STATE="${ROOT}var/lib/folio-studio"                  # what was installed, file by file
TESTING="${FOLIO_TESTING:-}"                         # (tests: no Fedora, no dnf)

say()  { printf '\033[1m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*" >&2; }
die()  { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

MODE=install RPMFUSION=ask
for a in "$@"; do
  case "$a" in
    --uninstall|--remove) MODE=uninstall ;;
    --check) MODE=check ;;
    --yes|-y) [ "$RPMFUSION" = ask ] && RPMFUSION=yes ;;
    --no-rpmfusion) RPMFUSION=no ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "Unknown option: $a (try --help)" ;;
  esac
done

# ------------------------------------------------------------------ where we are
if [ "$(id -u)" != 0 ]; then
  [ -f "$0" ] || die "Save this script to a file first, then run it: bash install-folio-fedora.sh"
  say "Folio Studio needs administrator rights to install; sudo will ask for your password."
  exec sudo bash "$0" "$@"
fi
if [ -z "$TESTING" ]; then
  . /etc/os-release
  [ "${ID:-}" = fedora ] || die "This script is for Fedora (this is ${PRETTY_NAME:-unknown})."
  [ ! -e /run/ostree-booted ] || die "This is an image-based Fedora (Kinoite, Silverblue): /usr can't be written to, so the apps can't be installed this way."
  [ "$(uname -m)" = x86_64 ] || die "Folio Studio's apps are built for 64-bit PCs (x86_64); this is $(uname -m)."
fi

if dnf --version 2>/dev/null | grep -q dnf5; then SKIP=(--skip-unavailable); else SKIP=(--setopt=strict=0); fi

# ------------------------------------------------------------------ what each app needs from Fedora
# (Fedora's package names; the check at the end reports anything that didn't come in.)
NEED_ALL=(python3 python3-gobject python3-cairo gtk3 librsvg2 gdk-pixbuf2 fontconfig
          google-carlito-fonts google-crosextra-caladea-fonts liberation-fonts
          dejavu-sans-fonts dejavu-serif-fonts xdg-utils cups-client
          desktop-file-utils gtk-update-icon-cache shared-mime-info
          xdg-desktop-portal xdg-desktop-portal-kde)
NEED_OFFICE=(poppler-glib python3-pillow python3-enchant enchant2 python3-cryptography python3-shapely
             hunspell hunspell-en-US hyphen-en mythes-en unixODBC python3-pyodbc
             speech-dispatcher python3-speechd espeak-ng)
NEED_MEDIA=(gstreamer1 gstreamer1-plugins-base gstreamer1-plugins-good gstreamer1-plugins-good-gtk
            gstreamer1-plugins-bad-free gstreamer1-plugins-ugly-free gstreamer1-plugin-libav
            gstreamer1-plugin-openh264 gstreamer1-editing-services python3-gstreamer1
            pipewire-gstreamer python3-numpy python3-mutagen libsecret mkvtoolnix
            wodim genisoimage cdparanoia util-linux)
NEED_DRAW=(libX11 libxcb libXcursor libXi libxkbcommon libxkbcommon-x11 libwayland-client
           wl-clipboard xclip sane-backends)
NEED_GABLE=(qt6-qtbase qt6-qtbase-gui qt6-qtsvg qt6-qtwayland qt6-qtimageformats mesa-libGLU zlib-ng-compat)
# from RPM Fusion: full ffmpeg (with x264) and the x264 GStreamer encoder
NEED_FUSION=(gstreamer1-plugins-ugly gstreamer1-plugins-bad-freeworld)

# ------------------------------------------------------------------ the part done in Python
# Reads the signed package list, downloads and checks each package, and installs or removes
# its files, keeping a list of them so that an update or --uninstall can take them away again.
PY=$(cat <<'PYEOF'
import hashlib, io, os, re, shutil, sys, tarfile, urllib.request

mode, site, state, root, tmp = sys.argv[1:6]
os.makedirs(state, exist_ok=True)

def stanzas(text):
    for block in text.strip().split("\n\n"):
        d = {}
        for line in block.splitlines():
            if line[:1] in " \t" or ":" not in line:
                continue
            k, v = line.split(":", 1)
            d[k.strip()] = v.strip()
        if d.get("Package"):
            yield d

def deps(field):
    return [re.split(r"[ (|]", part.strip())[0] for part in field.split(",") if part.strip()]

def installed():
    return sorted(f[:-5] for f in os.listdir(state) if f.endswith(".list"))

def target(p):
    return os.path.join(root, p.lstrip("./"))

def remove(pkg, keep=()):
    """Take away a package's files (all of them, or those not in keep)."""
    lst = os.path.join(state, pkg + ".list")
    if not os.path.exists(lst):
        return
    keep = set(keep)
    for name in ("lib", "share"):
        d = target("usr/%s/%s" % (name, pkg))
        if os.path.isdir(d):
            for dirpath, dirs, _files in os.walk(d):
                for x in dirs:
                    if x == "__pycache__":
                        shutil.rmtree(os.path.join(dirpath, x), ignore_errors=True)
    lines = open(lst).read().splitlines()
    files = [l[2:] for l in lines if l.startswith("f ")]
    dirs = [l[2:] for l in lines if l.startswith("d ")]
    for f in files:
        if f in keep:
            continue
        try:
            os.unlink(target(f))
        except FileNotFoundError:
            pass
    for d in sorted(dirs, key=len, reverse=True):     # only folders left empty
        if d not in keep:
            try:
                os.rmdir(target(d))
            except OSError:
                pass
    if not keep:
        for f in (lst, os.path.join(state, pkg + ".version")):
            if os.path.exists(f):
                os.unlink(f)

def data_tar(deb):
    """The files of a .deb (an ar archive holding data.tar.xz)."""
    with open(deb, "rb") as fh:
        if fh.read(8) != b"!<arch>\n":
            raise SystemExit("%s isn't a package" % deb)
        while True:
            head = fh.read(60)
            if len(head) < 60:
                break
            name = head[:16].decode().strip().rstrip("/")
            size = int(head[48:58].decode().strip())
            body = fh.read(size)
            if size % 2:
                fh.read(1)
            if name.startswith("data.tar"):
                return tarfile.open(fileobj=io.BytesIO(body), mode="r:*")
    raise SystemExit("%s has no files in it" % deb)

ALLOWED = ("usr/", "etc/fonts/")

def install(pkg, deb, version):
    t = data_tar(deb)
    members, files, dirs = [], [], []
    for m in t.getmembers():
        n = m.name.lstrip("./")
        if not n:
            continue
        if n.startswith("/") or ".." in n.split("/") or not (n + "/").startswith(ALLOWED) and n not in ("usr", "etc"):
            raise SystemExit("%s holds an unexpected path: %s" % (pkg, m.name))
        if not (m.isfile() or m.isdir() or m.issym()):
            raise SystemExit("%s holds an unexpected kind of file: %s" % (pkg, m.name))
        m.name = n
        m.uid = m.gid = 0
        m.uname = m.gname = "root"
        members.append(m)
        (dirs if m.isdir() else files).append(n)
    remove(pkg, keep=set(files) | set(dirs))      # what the old version had and this one doesn't
    for m in members:
        dest = target(m.name)
        if m.isdir():
            os.makedirs(dest, exist_ok=True)
            os.chmod(dest, 0o755)
            continue
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        if os.path.lexists(dest) and (os.path.islink(dest) or not os.path.isdir(dest)):
            os.unlink(dest)
        if m.issym():
            os.symlink(m.linkname, dest)
        else:
            with t.extractfile(m) as src, open(dest + ".folio-new", "wb") as out:
                shutil.copyfileobj(src, out)
            os.chmod(dest + ".folio-new", m.mode & 0o7777)
            os.replace(dest + ".folio-new", dest)
    with open(os.path.join(state, pkg + ".list"), "w") as fh:
        fh.write("".join("d %s\n" % d for d in dirs
                         if "folio" in d or d.startswith("usr/share/doc/")))     # only the apps' own folders
        fh.write("".join("f %s\n" % f for f in files))
    with open(os.path.join(state, pkg + ".version"), "w") as fh:
        fh.write(version + "\n")

if mode == "uninstall":
    for pkg in installed():
        remove(pkg)
        print("  removed %s" % pkg)
    sys.exit(0)

# install / update: the packages Folio Studio is made of, from the checked package list
packages = {s["Package"]: s for s in stanzas(open(os.path.join(tmp, "Packages")).read())}
studio = packages.get("folio-studio") or sys.exit("The package list has no Folio Studio in it.")
want = deps(studio.get("Depends", ""))
print("Folio Studio %s: %s" % (studio["Version"], ", ".join(w.replace("folio-", "") for w in want)))
for pkg in installed():
    if pkg not in want:                         # a Folio app that has been discontinued since
        remove(pkg)
        print("  removed %s (no longer part of Folio Studio)" % pkg)
for pkg in want:
    s = packages.get(pkg) or sys.exit("The package list has no %s in it." % pkg)
    vf = os.path.join(state, pkg + ".version")
    if os.path.exists(vf) and open(vf).read().strip() == s["Version"] and mode != "reinstall":
        print("  %-13s %s, already installed" % (pkg, s["Version"]))
        continue
    deb = os.path.join(tmp, os.path.basename(s["Filename"]))
    url = site.rstrip("/") + "/" + s["Filename"].lstrip("./")
    with urllib.request.urlopen(url, timeout=120) as r, open(deb, "wb") as out:
        shutil.copyfileobj(r, out)
    if hashlib.sha256(open(deb, "rb").read()).hexdigest() != s["SHA256"]:
        sys.exit("%s didn't download intact (its checksum doesn't match the signed list)." % pkg)
    install(pkg, deb, s["Version"])
    print("  %-13s %s, installed" % (pkg, s["Version"]))
PYEOF
)

# ------------------------------------------------------------------ the check of what works
CHECK=$(cat <<'PYEOF'
import ctypes, os, shutil, subprocess, sys
root = sys.argv[1]
miss = {}
def need(app, ok, what):
    if not ok:
        miss.setdefault(app, []).append(what)

try:
    import gi
except ImportError:
    gi = None
need("all", gi is not None, "python3-gobject")
def typelib(name, ver):
    if gi is None:
        return False
    try:
        gi.require_version(name, ver)
        __import__("gi.repository." + name)
        return True
    except (ValueError, ImportError):
        return False
def module(name):
    try:
        __import__(name)
        return True
    except Exception:
        return False
def core(folder, name):
    sys.path.insert(0, os.path.join(root, "usr/lib", folder))
    try:
        return module(name)
    finally:
        sys.path.pop(0)
def lib(name):
    try:
        ctypes.CDLL(name)
        return True
    except OSError:
        return False

need("all", typelib("Gtk", "3.0"), "GTK 3 (gtk3)")
need("all", module("cairo"), "python3-cairo")
for app in ("Page", "Sheet"):
    need(app, typelib("Poppler", "0.18"), "poppler-glib (PDF)")
need("Page", core("folio-page", "folio_core"), "its engine didn't load")
need("Sheet", core("folio-sheet", "folio_sheets_core"), "its engine didn't load")
need("Show", core("folio-show", "deliver_core"), "its engine didn't load")
need("Page", module("PIL"), "python3-pillow")
need("Page", module("enchant"), "python3-enchant (spelling)")
need("Sheet", lib("libhunspell-1.7.so.0"), "hunspell (spelling)")
for app in ("Sheet", "Show"):
    need(app, module("cryptography"), "python3-cryptography")
need("Show", module("shapely"), "python3-shapely")
need("Chord", module("mutagen"), "python3-mutagen")
need("Reel", module("numpy"), "python3-numpy")
need("Reel", typelib("GES", "1.0"), "gstreamer1-editing-services")

gst = typelib("Gst", "1.0")
for app in ("Chord", "Reel"):
    need(app, gst, "GStreamer (gstreamer1)")
if gst:
    from gi.repository import Gst
    Gst.init(None)
    el = lambda n: Gst.ElementFactory.find(n) is not None
    for app in ("Chord", "Reel"):
        need(app, el("gtksink"), "gstreamer1-plugins-good-gtk (the picture in the window)")
        need(app, el("avdec_h264") or el("openh264dec"), "an H.264 decoder (gstreamer1-plugin-libav)")
    need("Chord", el("cdparanoiasrc") or el("cdiocddasrc"), "a CD reader for GStreamer (CD import)")
    need("Chord", el("subparse"), "subtitles (gstreamer1-plugins-base)")
    need("Reel", el("x264enc"), "the x264 encoder (gstreamer1-plugins-ugly from RPM Fusion): MP4 export and recording")
    need("Reel", el("avenc_aac") or el("voaacenc") or el("fdkaacenc"), "an AAC encoder (gstreamer1-plugin-libav)")
    need("Reel", el("pipewiresrc"), "pipewire-gstreamer (screen recording on Wayland)")
    need("Reel", el("webmmux") and el("vp8enc"), "WebM export (gstreamer1-plugins-good)")

ff = shutil.which("ffmpeg")
need("Reel", ff, "ffmpeg")
if ff:
    enc = subprocess.run([ff, "-hide_banner", "-encoders"], capture_output=True, text=True).stdout
    need("Reel", "libx264" in enc, "ffmpeg with x264 (RPM Fusion's ffmpeg): steadying, speed changes")
need("Chord", shutil.which("wodim"), "wodim (burning CDs)")
need("Chord", shutil.which("genisoimage"), "genisoimage (data discs)")
need("Chord", shutil.which("mkvpropedit"), "mkvtoolnix (Get Info for MKV files)")
need("Chord", typelib("Secret", "1"), "libsecret (passcodes in KWallet)")
need("all", shutil.which("lp"), "cups-client (printing)")

g = os.path.join(root, "usr/bin/folio-gable")
if os.path.exists(g) and shutil.which("ldd"):
    gone = [l.split()[0] for l in subprocess.run(["ldd", g], capture_output=True, text=True).stdout.splitlines() if "not found" in l]
    need("Gable", not gone, "Qt 6 libraries: " + ", ".join(gone))
for so in ("libX11.so.6", "libxkbcommon.so.0", "libwayland-client.so.0", "libXcursor.so.1", "libXi.so.6"):
    need("Draw", lib(so), so)

apps = ["Page", "Sheet", "Show", "Draw", "Gable", "Chord", "Reel"]
if miss.get("all"):
    print("  Every app is missing: " + "; ".join(miss["all"]))
for a in apps:
    print("  %-6s %s" % (a, "ready" if not miss.get(a) else "missing " + "; ".join(miss[a])))
PYEOF
)

caches() {
  [ -z "$TESTING" ] || return 0
  command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || true
  command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
  command -v update-mime-database >/dev/null && update-mime-database /usr/share/mime || true
  command -v fc-cache >/dev/null && fc-cache -s >/dev/null 2>&1 || true
}

if [ "$MODE" = check ]; then
  say "What works:"
  python3 -c "$CHECK" "$ROOT"
  exit 0
fi

if [ "$MODE" = uninstall ]; then
  [ -d "$STATE" ] || die "Folio Studio isn't installed by this script here."
  say "Removing Folio Studio..."
  python3 -c "$PY" uninstall "$SITE" "$STATE" "$ROOT" /tmp
  rmdir "$STATE" 2>/dev/null || true
  caches
  say "Folio Studio is removed. The Fedora packages it used, and your documents and settings, are left as they were."
  exit 0
fi

# ------------------------------------------------------------------ 1. Fedora's packages
if [ -z "$TESTING" ]; then
  if [ "$RPMFUSION" = ask ] && ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
    echo
    echo "Folio Reel makes MP4 films and records the screen with the x264 encoder, and steadies and"
    echo "retimes footage with ffmpeg's x264. Fedora leaves x264 out; RPM Fusion (free) has it."
    read -r -p "Enable RPM Fusion for this? [Y/n] " ans
    case "${ans:-y}" in [nN]*) RPMFUSION=no ;; *) RPMFUSION=yes ;; esac
  fi
  if [ "$RPMFUSION" = yes ] && ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
    say "Enabling RPM Fusion (free)..."
    dnf install -y "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm"
  fi
  say "Installing what the apps need from Fedora..."
  dnf install -y "${SKIP[@]}" "${NEED_ALL[@]}" "${NEED_OFFICE[@]}" "${NEED_MEDIA[@]}" "${NEED_DRAW[@]}" "${NEED_GABLE[@]}"
  if rpm -q rpmfusion-free-release >/dev/null 2>&1; then
    say "Video from RPM Fusion: ffmpeg with x264, and the x264 encoder for GStreamer..."
    if rpm -q ffmpeg-free >/dev/null 2>&1; then
      dnf swap -y ffmpeg-free ffmpeg --allowerasing
    else
      dnf install -y "${SKIP[@]}" ffmpeg
    fi
    dnf install -y "${SKIP[@]}" "${NEED_FUSION[@]}"
  else
    dnf install -y "${SKIP[@]}" ffmpeg-free
  fi
  missing=()
  for p in "${NEED_ALL[@]}" "${NEED_OFFICE[@]}" "${NEED_MEDIA[@]}" "${NEED_DRAW[@]}" "${NEED_GABLE[@]}"; do
    rpm -q "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  [ ${#missing[@]} -eq 0 ] || warn "Not in Fedora's repositories here: ${missing[*]} (the check below says what that affects)."
fi

# ------------------------------------------------------------------ 2. the signed package list
command -v gpg >/dev/null || dnf install -y gnupg2
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
say "Fetching Folio Studio from $SITE ..."
fetch() {   # fetch URL FILE
  python3 -c 'import shutil, sys, urllib.request
with urllib.request.urlopen(sys.argv[1], timeout=60) as r, open(sys.argv[2], "wb") as o:
    shutil.copyfileobj(r, o)' "$1" "$2" 2>/dev/null
}
fetch "$SITE/folio-studio-archive-keyring.gpg" "$TMP/key.gpg" || die "Couldn't reach $SITE"
fetch "$SITE/InRelease" "$TMP/InRelease" || die "Couldn't fetch the package list."
fetch "$SITE/Packages" "$TMP/Packages" || die "Couldn't fetch the package list."
export GNUPGHOME="$TMP/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --import "$TMP/key.gpg" 2>/dev/null
gpg --batch --with-colons --list-keys 2>/dev/null | grep -q "^fpr:::::::::$FPR:" \
  || die "The site's key isn't Folio Studio's key. Nothing was installed."
gpg --batch --status-fd 1 --output "$TMP/Release" --decrypt "$TMP/InRelease" 2>/dev/null \
  | awk -v f="$FPR" '$2=="VALIDSIG" && ($3==f || $NF==f) {ok=1} END {exit !ok}' \
  || die "The package list isn't signed by Folio Studio's key. Nothing was installed."
want=$(awk '/^SHA256:/ {s=1; next} /^[^ ]/ {s=0} s && $3=="Packages" {print $1}' "$TMP/Release")
have=$(sha256sum "$TMP/Packages" | cut -d' ' -f1)
[ -n "$want" ] && [ "$want" = "$have" ] || die "The package list doesn't match its signature. Nothing was installed."

# ------------------------------------------------------------------ 3. the apps
python3 -c "$PY" install "$SITE" "$STATE" "$ROOT" "$TMP"
for d in "$ROOT"usr/lib/folio-*; do
  [ -d "$d" ] && python3 -m compileall -q "$d" >/dev/null 2>&1 || true
done
if [ -z "$TESTING" ] && command -v restorecon >/dev/null; then
  restorecon -RF /usr/lib/folio-* /usr/share/folio* /usr/bin/folio* /etc/fonts/conf.d 2>/dev/null || true
fi
caches

echo
say "What works:"
python3 -c "$CHECK" "$ROOT"
echo
say "Folio Studio is installed. Its apps are in the application menu under Office, Graphics and Multimedia."
echo "Run this script again to update; --uninstall removes the apps."
