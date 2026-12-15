#!/bin/sh
# Pigeon Browser installer (macOS).
#
#   curl -fsSL https://github.com/npmiaman/pigeon-browser/releases/latest/download/install.sh | sh
#
# Installs, all inside ~/Pigeon (nothing else on the Mac is changed):
#   - Pigeon Browser: its compiled code, its own Python (via uv), and the browser engine it drives (Camoufox)
#   - the Pigeon Browser extension, into every VS Code, Cursor and Windsurf it finds
# Run it again to update. The extension also updates itself and this folder when a new release is out.
#
# Settings (environment):
#   PIGEON_DIR=~/Pigeon        where to install
#   PIGEON_VERSION=0.1.2       a release, instead of the latest
#   PIGEON_SKIP_EDITOR=1       don't install the editor extension
#   PIGEON_UPDATE=1            run by the extension's updater: no editor install, shorter output
#   PIGEON_FROM=/some/folder   use release files from this folder instead of downloading them (testing)
set -eu

REPO="npmiaman/pigeon-browser"
DIR="${PIGEON_DIR:-$HOME/Pigeon}"
VERSION="${PIGEON_VERSION:-latest}"
FROM="${PIGEON_FROM:-}"
UPDATE="${PIGEON_UPDATE:-}"
SKIP_EDITOR="${PIGEON_SKIP_EDITOR:-$UPDATE}"

UV_VERSION=0.13.15   # pinned: every install gets the uv this release was tested with
PY_VERSION=3.12.13   # pinned: Pigeon Browser is compiled for exactly this Python

say() { printf '\033[1m%s\033[0m\n' "$*"; }
note() { printf '  %s\n' "$*"; }
die() { printf '\033[31mPigeon Browser could not be installed: %s\033[0m\n' "$*" >&2; exit 1; }

case "$(uname -s)" in
  Darwin) ;;
  *) die "this installer is for macOS. On Windows, in PowerShell: irm https://github.com/$REPO/releases/latest/download/install.ps1 | iex. Linux is coming." ;;
esac
command -v curl >/dev/null || die "curl is missing."
# Ready-made packages exist for Apple silicon on macOS 15 and later. Elsewhere one package is built here, which needs
# Apple's command line tools.
if [ "$(uname -m)" != arm64 ] || [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 15 ]; then
  xcode-select -p >/dev/null 2>&1 || die "this Mac needs Apple's command line tools first. Run: xcode-select --install, then run this again."
fi

case "$(uname -m)" in arm64) PLAT=macos-arm64; UVA=aarch64 ;; *) PLAT=macos-x64; UVA=x86_64 ;; esac
PKG="pigeon-browser-$PLAT.tar.gz"   # Pigeon Browser compiled for this Mac: no source code in it

if [ "$VERSION" = latest ]; then BASE="https://github.com/$REPO/releases/latest/download"
else BASE="https://github.com/$REPO/releases/download/v${VERSION#v}"; fi

mkdir -p "$DIR"
DIR="$(cd "$DIR" && pwd)"

# One install at a time (two editors may update at once). A lock older than 30 minutes is left over from a crash.
LOCK="$DIR/.install-lock"
if [ -d "$LOCK" ] && [ -n "$(find "$LOCK" -maxdepth 0 -mmin +30 2>/dev/null)" ]; then rmdir "$LOCK" 2>/dev/null || true; fi
mkdir "$LOCK" 2>/dev/null || die "another Pigeon install is running in $DIR. Try again in a few minutes."
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pigeon-install.XXXXXX")"
trap 'rm -rf "$TMP"; rmdir "$LOCK" 2>/dev/null || true' EXIT INT TERM

say "Pigeon Browser → $DIR"

# 1. The release files, checked against the release's SHA256SUMS.
note "downloading the release"
for f in SHA256SUMS "$PKG" pigeon-browser.vsix; do
  if [ -n "$FROM" ]; then cp "$FROM/$f" "$TMP/$f" || die "$FROM/$f is missing."
  else curl -fsSL --retry 3 -o "$TMP/$f" "$BASE/$f" || die "could not download $BASE/$f"; fi
done
for f in "$PKG" pigeon-browser.vsix; do
  want="$(awk -v f="$f" '$2 == f { print $1 }' "$TMP/SHA256SUMS")"
  [ -n "$want" ] && [ "$(shasum -a 256 "$TMP/$f" | cut -d' ' -f1)" = "$want" ] \
    || die "the downloaded files don't match the release's checksums. Nothing was changed."
done
mkdir "$TMP/src" && tar -xzf "$TMP/$PKG" -C "$TMP/src" || die "could not unpack the release."
NEW="$(cat "$TMP/src/VERSION")"
MOD="$(cd "$TMP/src" && ls pigeon_browser.*.so 2>/dev/null | head -1)"
[ -n "$MOD" ] && [ -d "$TMP/src/pigeon_browser" ] || die "the release has no Pigeon Browser for this Mac."

# Put NEW in place of DEST. If anything fails, DEST is left as it was.
swap() {
  new="$1"; dest="$2"; old="$2.old"
  rm -rf "$old"
  if [ -e "$dest" ]; then mv "$dest" "$old" || die "could not replace $dest. Nothing was changed."; fi
  if ! mv "$new" "$dest"; then
    [ -e "$old" ] && mv "$old" "$dest"
    die "could not put the new $dest in place; the old one is kept."
  fi
  rm -rf "$old"
}

# 2. uv, which brings its own Python. Always this installer's own pinned copy in $DIR/.tools, never one already on the Mac.
export UV_PYTHON_INSTALL_DIR="$DIR/.tools/python" UV_CACHE_DIR="$DIR/.tools/cache"
UV="$DIR/.tools/uv"
if [ ! -x "$UV" ] || [ "$(cat "$DIR/.tools/uv.version" 2>/dev/null)" != "$UV_VERSION" ]; then
  note "getting uv $UV_VERSION (Python's installer, from astral.sh)"
  UVF="uv-$UVA-apple-darwin.tar.gz"
  UVU="https://github.com/astral-sh/uv/releases/download/$UV_VERSION/$UVF"
  curl -fsSL --retry 3 -o "$TMP/$UVF" "$UVU" && curl -fsSL --retry 3 -o "$TMP/$UVF.sha256" "$UVU.sha256" || die "could not download uv."
  [ "$(shasum -a 256 "$TMP/$UVF" | cut -d' ' -f1)" = "$(cut -d' ' -f1 <"$TMP/$UVF.sha256")" ] || die "uv's download doesn't match its checksum."
  mkdir -p "$TMP/uv" "$DIR/.tools" && tar -xzf "$TMP/$UVF" -C "$TMP/uv" || die "could not unpack uv."
  cp "$TMP/uv/uv-$UVA-apple-darwin/uv" "$DIR/.tools/uv.new" && chmod +x "$DIR/.tools/uv.new" && mv "$DIR/.tools/uv.new" "$UV" || die "uv did not install."
  printf '%s\n' "$UV_VERSION" >"$DIR/.tools/uv.version"
fi

# 3. Python 3.12.13 of its own (never the Mac's), and Pigeon Browser's packages at the exact versions it was tested with.
# Skipped when they are already installed. Otherwise built next to the old ones, checked, then swapped in, so a failed
# install never leaves the old one broken.
REQ="$TMP/src/requirements.txt"
if [ -x "$DIR/.venv/bin/python" ] && cmp -s "$REQ" "$DIR/.venv/pigeon-requirements.txt" \
   && "$DIR/.venv/bin/python" -c "import sys, camoufox, playwright; sys.exit(sys.version_info[:3] != tuple(map(int, '$PY_VERSION'.split('.'))))" >/dev/null 2>&1; then
  note "Python packages up to date"
else
  note "setting up Python $PY_VERSION and packages"
  rm -rf "$DIR/.venv.new"
  "$UV" venv --quiet --relocatable --python "cpython-$PY_VERSION-macos-$UVA-none" --python-preference only-managed "$DIR/.venv.new" || die "could not set up Python."
  "$UV" pip install --quiet --python "$DIR/.venv.new/bin/python" -r "$REQ" || { rm -rf "$DIR/.venv.new"; die "the Python packages did not install. Nothing was changed."; }
  "$DIR/.venv.new/bin/python" -c "import camoufox, playwright, httpx" || { rm -rf "$DIR/.venv.new"; die "the Python packages don't load. Nothing was changed."; }
  cp "$REQ" "$DIR/.venv.new/pigeon-requirements.txt"
  swap "$DIR/.venv.new" "$DIR/.venv"
fi

# 4. The code: the compiled module, and the pigeon_browser folder next to it with the files it reads (no code: Python
# loads the module because the folder has no __init__.py). Each swapped in whole, so nothing is left half-copied.
rm -rf "$DIR/.pigeon_browser.new" "$DIR/.$MOD.new"
cp "$TMP/src/$MOD" "$DIR/.$MOD.new"
cp -R "$TMP/src/pigeon_browser" "$DIR/.pigeon_browser.new"
xattr -dr com.apple.quarantine "$DIR/.$MOD.new" "$DIR/.pigeon_browser.new" 2>/dev/null || true
swap "$DIR/.$MOD.new" "$DIR/$MOD"
swap "$DIR/.pigeon_browser.new" "$DIR/pigeon_browser"
for f in "$DIR"/pigeon_browser.*.so; do [ "$f" = "$DIR/$MOD" ] || rm -f "$f"; done   # an older Python's build
cp "$REQ" "$DIR/requirements.txt"
mkdir -p "$DIR/profiles" "$DIR/runs"

# 5. The browser engine (Camoufox, a Firefox build, about 300 MB once). Pigeon Browser makes its own app from it on first open.
if ! "$DIR/.venv/bin/python" -c "from camoufox.pkgman import camoufox_path; camoufox_path(download_if_missing=False)" >/dev/null 2>&1; then
  note "downloading the browser engine (a few minutes the first time)"
  # Three tries for a flaky network. GitHub lets a network ask about releases 60 times an hour without a login;
  # on a shared network (office, VPN, mobile carrier) that can run out, and only waiting or a GITHUB_TOKEN helps.
  ok=""
  for try in 1 2 3; do
    if "$DIR/.venv/bin/python" -m camoufox fetch >"$TMP/fetch.log" 2>&1; then ok=1; break; fi
    grep -qi "rate limit" "$TMP/fetch.log" && break
    [ "$try" -lt 3 ] && { note "the download stopped; trying again"; sleep $((try * 10)); }
  done
  if [ -z "$ok" ]; then
    tail -20 "$TMP/fetch.log"
    grep -qi "rate limit" "$TMP/fetch.log" && die "GitHub is limiting downloads from your network for now. Run the same command again in an hour (what is already installed is kept)."
    die "the browser engine did not download. Check your internet connection and run the same command again."
  fi
fi

# The extension's updater changes this folder only when this file is here, so a folder set up by hand is never touched.
printf '{"version": "%s", "installed": "%s"}\n' "$NEW" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$DIR/.pigeon-install"

# 6. The editor extension.
EDITORS=""
if [ -z "$SKIP_EDITOR" ]; then
  for cli in \
    "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" \
    "$HOME/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" \
    "/Applications/Cursor.app/Contents/Resources/app/bin/cursor" \
    "$HOME/Applications/Cursor.app/Contents/Resources/app/bin/cursor" \
    "/Applications/Windsurf.app/Contents/Resources/app/bin/windsurf" \
    "$HOME/Applications/Windsurf.app/Contents/Resources/app/bin/windsurf"; do
    [ -x "$cli" ] || continue
    app="$(basename "$(dirname "$(dirname "$(dirname "$(dirname "$(dirname "$cli")")")")")" .app)"
    if "$cli" --install-extension "$TMP/pigeon-browser.vsix" --force >/dev/null 2>&1; then
      EDITORS="$EDITORS, $app"; note "extension installed in $app"
    else note "could not install the extension in $app"; fi
  done
  if [ -z "$EDITORS" ]; then
    cp "$TMP/pigeon-browser.vsix" "$DIR/pigeon-browser.vsix"
    note "no VS Code, Cursor or Windsurf found. Install VS Code (https://code.visualstudio.com), then run this again,"
    note "or install $DIR/pigeon-browser.vsix by hand: Extensions → ⋯ → Install from VSIX…"
  fi
fi

[ -n "$UPDATE" ] && { say "Pigeon Browser $NEW installed."; exit 0; }

CLAUDE=""
for c in "$(command -v claude || true)" "$HOME/.local/bin/claude" "$HOME/.claude/local/claude" /opt/homebrew/bin/claude /usr/local/bin/claude; do
  [ -n "$c" ] && [ -x "$c" ] && { CLAUDE="$c"; break; }
done

echo
say "Pigeon Browser $NEW is installed."
if [ -n "$EDITORS" ]; then
  note "Open ${EDITORS#, } and click the Pigeon icon in the left bar. If the window was already open: Cmd+Shift+P → Developer: Reload Window."
fi
if [ -z "$CLAUDE" ]; then
  note "The chat runs on your own Claude Code, which isn't installed yet: https://claude.com/claude-code"
fi
note "Questions: aman@trypigeon.in"
