#!/data/data/com.termux/files/usr/bin/bash
# t-launcher 9.6 phone test (Nov 29): public 9.6 = 9.5 + boxkey (v3)
# Run it in Termux:   bash ~/storage/downloads/t96-test.sh
#
# 1. Installs and uninstalls public 9.6 in a throwaway folder
# 2. Tests boxkey there with a pretend proot-distro (downloads no Linux)
# 3. Checks public boxkey is the exact same one you tested on a real box (Nov 26)
# 4. Shows your real boxes and proot-distro version (looks only)
# 5. Checks that your own copy (full) wasn't touched
#
# Your real t-launcher stays on your full copy the whole time.
# Nothing here pushes, merges or posts anything, and no container is made or removed.

BR=v9.6
GH="https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher"
RAW="$GH/$BR"
FULLLINE="curl -fsSL $GH/full/install.sh | bash -s -- --addons storekey boxkey"
OUT="$HOME/storage/downloads"; { [ -d "$OUT" ] && [ -w "$OUT" ]; } || OUT="$HOME"
REP="$OUT/t96-test-report.txt"
PASS=0; FAIL=0; FAILED=""
: > "$REP"

say()  { printf '%s\n' "$*" | tee -a "$REP"; }
ok()   { PASS=$((PASS + 1)); say "  PASS  $*"; }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED
   - $*"; say "  FAIL  $*"; }
check(){ local what="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
has()  { grep -qF -- "$2" <<<"$1"; }
sums() { sha256sum "$PREFIX/bin/t-launcher" "$HOME/bin/boxkey" "$HOME/bin/storekey" "$HOME/bin/cleankey" "$HOME/.local/share/t-launcher/INDEX" 2>/dev/null; }
boxdirs() { ls -1 "$PREFIX/var/lib/proot-distro/containers" "$PREFIX/var/lib/proot-distro/installed-rootfs" 2>/dev/null; }

say "t-launcher 9.6 phone test · $(date '+%Y-%m-%d %H:%M')"
say "Device: $(getprop ro.product.model 2>/dev/null) · Android $(getprop ro.build.version.release 2>/dev/null)"
MINE="$(grep -m1 '^VERSION=' "$PREFIX/bin/t-launcher" 2>/dev/null | cut -d' ' -f1)"
say "Your copy: ${MINE:-no t-launcher found}"
command -v curl >/dev/null || { say "Needs curl first:  pkg install curl"; exit 1; }
BEFORE="$(sums)"; BOXES_BEFORE="$(boxdirs)"

SB="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/t96.XXXXXX")" || { say "Couldn't make a temp folder."; exit 1; }
trap 'rm -rf "$SB"' EXIT
SH="$SB/home"; SP="$SB/usr"
mkdir -p "$SH/bin" "$SP/bin" "$SP/tmp"
sbenv() { env -u XDG_DATA_HOME -u XDG_CONFIG_HOME HOME="$SH" PREFIX="$SP" TMPDIR="$SP/tmp" PATH="$SP/bin:$SH/bin:$PATH" T_BRANCH="$BR" "$@"; }

# ---------------------------------------------------------------- 1
say ""
say "== 1. Install + uninstall public 9.6, in a throwaway folder =="
if curl -fsSL "$RAW/install.sh" -o "$SB/install.sh"; then
  out="$(sbenv bash "$SB/install.sh" --addons boxkey storekey offset 2>&1)"; echo "$out" >>"$REP"
  IX="$SH/.local/share/t-launcher/INDEX"
  check "install finished"                          has "$out" "Installed!"
  check "t-launcher is 9.6"                         grep -q '^VERSION=9\.6$' "$SP/bin/t-launcher"
  check "boxkey was installed"                      test -x "$SH/bin/boxkey"
  check "boxkey is in the install record"           grep -q "/bin/boxkey$" "$SH/.local/share/t-launcher/manifest"
  check "storekey is still there too"               test -x "$SH/bin/storekey"
  check "add-on list has 12 add-ons"                test "$(grep -c '^name:' "$IX")" -eq 12
  check "boxkey is in the add-on list"              grep -qx 'name: boxkey' "$IX"
  check "no menu groups in public 9.6"              bash -c '! grep -q "^group:" "$1"' _ "$IX"
  check "public t-launcher updates from main"       grep -q 'T_BRANCH:-main' "$SP/bin/t-launcher"
  check "public install.sh updates from main"       grep -q 'T_BRANCH:-main' "$SB/install.sh"
  d="$(sbenv bash "$SP/bin/t-launcher" --describe addon-boxkey 2>&1)"; echo "$d" >>"$REP"
  d="$(tr '\n' ' ' <<<"$d" | tr -s ' ')"   # the menu wraps lines to fit the screen
  check "Add-ons menu explains boxkey"              has "$d" "not Docker"
  check "...and warns that remove deletes for good" has "$d" "for good"
  check "t-launcher has no syntax errors"           bash -n "$SP/bin/t-launcher"
  check "boxkey has no syntax errors"               bash -n "$SH/bin/boxkey"
  printf '#!/bin/bash\necho mine\n' >"$SH/bin/mytool"; chmod +x "$SH/bin/mytool"
  mkdir -p "$SP/var/lib/proot-distro/containers/keepme/rootfs"
  out="$(sbenv bash "$SB/install.sh" --uninstall 2>&1)"; echo "$out" >>"$REP"
  check "uninstall removed t-launcher"              test ! -e "$SP/bin/t-launcher"
  check "uninstall removed boxkey"                  test ! -e "$SH/bin/boxkey"
  check "uninstall kept your own script"            test -f "$SH/bin/mytool"
  check "uninstall kept the container"              test -d "$SP/var/lib/proot-distro/containers/keepme/rootfs"
  check "...and told you it was kept"               has "$out" "Containers were kept"
  rm -rf "$SP/var/lib/proot-distro"
else
  bad "couldn't download install.sh from the $BR branch (no connection?)"
fi

# ---------------------------------------------------------------- 2
say ""
say "== 2. boxkey with a pretend proot-distro (downloads no Linux) =="
if curl -fsSL "$RAW/addons/boxkey" -o "$SB/boxkey"; then
  # pretend proot-distro 5: writes down what it was asked, makes an empty box folder
  cat >"$SP/bin/proot-distro" <<'PD'
#!/data/data/com.termux/files/usr/bin/bash
echo "$*" >>"$PREFIX/pd.log"
case "$1" in
  help)    echo "proot-distro version '5.10.3'" ;;
  install) n="$3"; mkdir -p "$PREFIX/var/lib/proot-distro/containers/$n/rootfs/usr/bin"
           : >"$PREFIX/var/lib/proot-distro/containers/$n/rootfs/usr/bin/apt-get" ;;
  remove)  rm -rf "$PREFIX/var/lib/proot-distro/containers/$2" ;;
esac
PD
  chmod +x "$SP/bin/proot-distro"
  bk() { sbenv bash "$SB/boxkey" "$@" </dev/null; }
  out="$(bk --version 2>&1)";                       check "boxkey is v3 (the fixed one)"        has "$out" "boxkey v3"
  out="$(bk help 2>&1)";                            check "help says no root, not Docker"       has "$out" "not Docker"
  out="$(bk guide 2>&1)";                           check "guide explains containers"           has "$out" "WHAT A CONTAINER IS"
  out="$(bk list 2>&1)";                            check "list with no boxes says how to make one" has "$out" "No containers yet"
  out="$(bk new ubuntu boxtest 2>&1)"; echo "$out" >>"$REP"
  check "new ubuntu asks for Ubuntu 24.04"          grep -qx 'install --name boxtest ubuntu:24.04' "$SP/pd.log"
  check "...and says it's done"                     has "$out" "boxtest is ready"
  out="$(bk list 2>&1)";                            check "list shows the new box"              bash -c 'grep -q boxtest <<<"$1" && grep -q apt <<<"$1"' _ "$out"
  out="$(bk new 'bad;name' 2>&1)";                  check "refuses a strange Linux name"        has "$out" "isn't a Linux boxkey knows"
  out="$(echo nope | sbenv bash "$SB/boxkey" remove boxtest 2>&1)"; echo "$out" >>"$REP"
  check "remove: wrong answer keeps the box"        test -d "$SP/var/lib/proot-distro/containers/boxtest/rootfs"
  check "...and says nothing was deleted"           has "$out" "Nothing was deleted"
  out="$(echo boxtest | sbenv bash "$SB/boxkey" remove boxtest 2>&1)"; echo "$out" >>"$REP"
  check "remove: typing the name removes it"        test ! -e "$SP/var/lib/proot-distro/containers/boxtest"
else
  bad "couldn't download boxkey from the $BR branch"
fi

# ---------------------------------------------------------------- 3
say ""
say "== 3. Same boxkey you tested on a real Ubuntu box =="
if [ -f "$SB/boxkey" ] && curl -fsSL "$GH/full/addons/boxkey" -o "$SB/boxkey-full"; then
  check "public boxkey = your full copy's boxkey"   cmp -s "$SB/boxkey" "$SB/boxkey-full"
else
  bad "couldn't download boxkey from both branches to compare"
fi

# ---------------------------------------------------------------- 4
say ""
say "== 4. Your real phone (looks only) =="
if command -v proot-distro >/dev/null; then
  say "  proot-distro: $(proot-distro help 2>&1 | grep -o "version '[0-9.]*'" | head -n1)"
else
  say "  proot-distro: not installed (fine, boxkey offers it the first time)"
fi
if [ -f "$SB/boxkey" ]; then
  bash "$SB/boxkey" list </dev/null 2>&1 | sed -e 's/\x1b\[[0-9;]*m//g' -e 's/^/    /' | tee -a "$REP" | head -12
fi

# ---------------------------------------------------------------- 5
say ""
say "== 5. Your own copy =="
check "your t-launcher and add-ons weren't touched" test "$BEFORE" = "$(sums)"
check "your real boxes weren't touched"             test "$BOXES_BEFORE" = "$(boxdirs)"

# ---------------------------------------------------------------- summary
say ""
say "== RESULT: $PASS passed, $FAIL failed =="
[ "$FAIL" -gt 0 ] && say "Failed:$FAILED"
say ""
say "Paste this RESULT block back to Claude, or just say if it all passed."
say "Report saved: ${REP/#"$HOME"/\~}"
case "$MINE" in
  *-full*) ;;
  *) say ""
     say "Your phone isn't on your full copy yet. To put it there:"
     say "  $FULLLINE" ;;
esac
