# Basic Productivity Software Suite (BPSS)

Seven desktop apps for Zorin OS, Linux Mint and Ubuntu:

| App | Package |
|---|---|
| Word Processor | `bpss-writer` |
| Spreadsheet | `bpss-sheet` |
| Presentations | `bpss-slides` |
| Paint | `bpss-paint` |
| 3D Modeler | `bpss-model` |
| Music Player | `bpss-music` |
| Video Editor | `bpss-video` |

Everything stays on the computer: no accounts, no cloud, no telemetry. The apps open and save the
common office formats (.docx, Excel-compatible .xlsx, .pptx, and the OpenDocument formats).

This repository holds what spans the apps: the `bpss` metapackage and installer with its signed
apt repository, one command for every app's tests, and the code the apps share.

## Install

```
sh bpss-<version>-installer.run                # install or update everything
sh bpss-<version>-installer.run --old-formats  # also LibreOffice's converter for old formats
sh bpss-<version>-installer.run --repo-only    # only set up the package source
sh bpss-<version>-installer.run --remove       # take it all off again
```

Or add the package source by hand (the commands are also on the package site):

```
sudo curl -fsSL -o /usr/share/keyrings/bpss-archive-keyring.gpg https://akeilan.github.io/bpss/bpss-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/bpss-archive-keyring.gpg] https://akeilan.github.io/bpss/ ./" | sudo tee /etc/apt/sources.list.d/bpss.list
sudo apt update
sudo apt install bpss
```

The installer installs from its own copy of the packages (so it works offline), then points apt at
the online package source (GitHub Pages, `gh-pages` branch). After that, new versions arrive
through the Software Updater.

**Moving from the suite's earlier name.** The installer removes the old package source, its key and
its on-disk repository. Each new package replaces the one it succeeds. On first start, each app
copies its settings from the old folders, which are left in place, and moves file-type defaults
to its new launcher. Launchers pinned to a dock or panel need pinning again.

## Tests

```
./run-tests.sh              # the installed apps, with the test scripts from their source trees
./run-tests.sh --source     # the source trees, engines' unit tests included
./run-tests.sh --quick --only model,suite
tests/machines.sh           # run-tests.sh on every release test machine (22.04, 22.04 without LibreOffice, 24.04)
tests/wl.sh CMD...          # run a test as a Wayland client (Weston inside the Xvfb)
```

Set `WRITER_SRC`, `SHEET_SRC`, `SLIDES_SRC`, `PAINT_SRC`, `MODEL_SRC`, `MUSIC_SRC` and `VIDEO_SRC`
if the sources aren't in `~/src`. A summary table lists every test file with its number of checks
and failures; the exit code is 0 only when all passed.

## Shared code

`shared/` and `tests/themecheck.py` are the one copy of code several apps carry.
`tools/sync_shared.sh` copies them into the apps; `--check` lists copies that differ.

## Testing policy

A release must pass on Ubuntu 22.04 and 24.04 (the bases of Zorin OS and Linux Mint), on X11 and
Wayland. Every app's `tools/release.sh` runs exactly that: source tests, then the installed package
on `/srv/jammy`, `/srv/nolo` (22.04 without LibreOffice) and `/srv/noble`, then a Wayland pass on
24.04. Other operating systems and processors are not part of a release (Product Owner).

`windows/` and `packaging/fedora/` are earlier ports. They still use the suite's old names and are
not built or tested by a release.

## Releases

`packaging/build-suite.sh <folder of debs> <output folder>` builds the metapackage, the signed
repository and the installer. `tools/publish.sh <output folder>` puts the repository on the
`gh-pages` branch as an ordinary commit (nothing is force-pushed). The signing key lives in
`~/.bpss-signing` on the release machine.

## Licence

MIT. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Each app lists the third-party parts it ships in
its own NOTICE file. The Carlito, Caladea and Liberation fonts are under the SIL Open Font License
1.1.
