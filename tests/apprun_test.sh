#!/bin/sh
# tools/appimage/AppRun, run the way RecompLauncher runs an unpacked AppImage and the way a player runs it without the launcher.
# A stub program stands in for build-linux/golgo13 and records the data folder it was given. No ROMs, no build, no window.
# Checks: under the launcher the game gets RECOMPLAUNCHER_DATA as GOLGO13_DATA, and the data of earlier starts
# (the per-user folder) is left exactly as it was, with nothing copied into RECOMPLAUNCHER_DATA; without the launcher nothing changes.
# Usage: sh tests/apprun_test.sh   (from the repository root, on Linux)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

# a minimal unpacked AppImage: AppRun + opt/golgo13 with a stub program
mkapp() {
  app="$1"; mkdir -p "$app/opt/golgo13/build-linux" "$app/usr/bin"
  cp "$ROOT/tools/appimage/AppRun" "$app/AppRun"; chmod +x "$app/AppRun"
  echo test > "$app/opt/golgo13/VERSION"
  cat > "$app/opt/golgo13/build-linux/golgo13" <<'EOF'
#!/bin/sh
{ echo "DATA=${GOLGO13_DATA-<unset>}"; echo "PWD=$(pwd)"; } > "$STUB_LOG"
EOF
  chmod +x "$app/opt/golgo13/build-linux/golgo13"
}

# data of earlier starts without the launcher, in SDL's per-user folder
export HOME="$T/home" XDG_DATA_HOME="$T/home/.local/share"
OLD="$XDG_DATA_HOME/golgo13-port/golgo13"
mkdir -p "$OLD/sessions" "$OLD/roms/golgo13"
printf '[options]\nlang=fr\n' > "$OLD/settings.ini"; echo g13knd > "$OLD/lastgame.txt"; echo cal > "$OLD/wiimote.cal"
echo rec > "$OLD/sessions/s1.bin"; echo rom > "$OLD/roms/golgo13/a.bin"
snap() { (cd "$OLD" && find . -print | sort | while read -r f; do if [ -f "$f" ]; then echo "$f $(cksum < "$f")"; else echo "$f"; fi; done); }
BEFORE="$(snap)"

# 1. started by the launcher: unpacked into "<library>/Golgo Renamed", started from another folder, APPIMAGE unset
LIB="$T/lib/Golgo Renamed"; mkapp "$LIB"; DATA="$LIB/recompdata"; mkdir -p "$DATA"
export STUB_LOG="$T/launcher.log"
(cd /tmp && env -u APPIMAGE -u GOLGO13_DATA RECOMPLAUNCHER=1 RECOMPLAUNCHER_DATA="$DATA" "$LIB/AppRun") || true
check "launcher: the game gets RECOMPLAUNCHER_DATA as its data folder" 'grep -qx "DATA=$DATA" "$STUB_LOG"'
check "launcher: the work tree is the unpacked folder" 'grep -qx "PWD=$LIB" "$STUB_LOG"'
check "launcher: the old per-user data is unchanged" '[ "$(snap)" = "$BEFORE" ]'
check "launcher: nothing is copied into RECOMPLAUNCHER_DATA" '[ -z "$(ls -A "$DATA")" ]'
check "launcher: no copy marker or journal" '[ ! -e "$DATA/.copied-from-golgo13-port" ] && [ ! -e "$DATA/.copying-from-golgo13-port" ]'

# 2. a second start: still nothing copied, old data still unchanged
(cd /tmp && env -u APPIMAGE -u GOLGO13_DATA RECOMPLAUNCHER=1 RECOMPLAUNCHER_DATA="$DATA" "$LIB/AppRun") || true
check "launcher, second start: old data unchanged, nothing copied" '[ "$(snap)" = "$BEFORE" ] && [ -z "$(ls -A "$DATA")" ]'

# 3. a GOLGO13_DATA the player set wins over the launcher's folder
MINE="$T/mine"
(cd /tmp && env -u APPIMAGE RECOMPLAUNCHER=1 RECOMPLAUNCHER_DATA="$DATA" GOLGO13_DATA="$MINE" "$LIB/AppRun") || true
check "launcher: the player's GOLGO13_DATA wins" 'grep -qx "DATA=$MINE" "$STUB_LOG"'

# 4. without the launcher: as before (work tree ./golgo13 next to the AppImage, data in the per-user folder)
PLAIN="$T/plain/squashfs-root"; mkapp "$PLAIN"; export STUB_LOG="$T/plain.log"
(cd /tmp && env -u RECOMPLAUNCHER -u RECOMPLAUNCHER_DATA -u GOLGO13_DATA APPIMAGE="$T/plain/golgo13.AppImage" "$PLAIN/AppRun") || true
check "no launcher: GOLGO13_DATA is not set (the game uses its per-user folder)" 'grep -qx "DATA=<unset>" "$STUB_LOG"'
check "no launcher: the work tree is ./golgo13 next to the AppImage" 'grep -qx "PWD=$T/plain/golgo13" "$STUB_LOG"'
check "no launcher: old data unchanged, no recompdata" '[ "$(snap)" = "$BEFORE" ] && [ ! -e "$PLAIN/recompdata" ] && [ ! -e "$T/plain/golgo13/recompdata" ]'

[ "$fails" -eq 0 ] && echo "all AppRun checks passed" || { echo "$fails AppRun check(s) failed"; exit 1; }
