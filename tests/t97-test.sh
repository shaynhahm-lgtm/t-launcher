#!/data/data/com.termux/files/usr/bin/bash
# t-launcher 9.7 phone test (Dec 12): public 9.7 = 9.6.1 + add-on menu groups
# Run it in Termux:   bash ~/storage/downloads/t97-test.sh
#
# 1. Installs public 9.7 in a throwaway folder
# 2. Checks the plain-text list (t-launcher --addons) shows the five groups
# 3. Opens MENU → Add-ons with a pretend picker and checks the groups, and one group alone
# 4. Checks t-t-10 kept its MENU row, and an older 9.6.1 launcher still reads the new add-on list
# 5. Checks the public group code is the same as your full copy's
# 6. Uninstalls the throwaway copy
# 7. Checks that your own copy (full) wasn't touched
#
# Your real t-launcher stays on your full copy the whole time.
# Nothing here pushes, merges or posts anything.

BR=v9.7
GH="https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher"
RAW="$GH/$BR"
FULLLINE="curl -fsSL $GH/full/install.sh | bash -s -- --addons storekey boxkey"
OUT="$HOME/storage/downloads"; { [ -d "$OUT" ] && [ -w "$OUT" ]; } || OUT="$HOME"
REP="$OUT/t97-test-report.txt"
PASS=0; FAIL=0; FAILED=""
: > "$REP"

say()  { printf '%s\n' "$*" | tee -a "$REP"; }
ok()   { PASS=$((PASS + 1)); say "  PASS  $*"; }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED
   - $*"; say "  FAIL  $*"; }
check(){ local what="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
has()  { grep -qF -- "$2" <<<"$1"; }
plain(){ sed -e 's/\x1b\[[0-9;]*m//g'; }
sums() { sha256sum "$PREFIX/bin/t-launcher" "$HOME"/bin/* "$HOME/.local/share/t-launcher/INDEX" "$HOME/.config/t-launcher/settings" 2>/dev/null; }

say "t-launcher 9.7 phone test · $(date '+%Y-%m-%d %H:%M')"
say "Device: $(getprop ro.product.model 2>/dev/null) · Android $(getprop ro.build.version.release 2>/dev/null)"
MINE="$(grep -m1 '^VERSION=' "$PREFIX/bin/t-launcher" 2>/dev/null | cut -d' ' -f1)"
say "Your copy: ${MINE:-no t-launcher found}"
command -v curl >/dev/null || { say "Needs curl first:  pkg install curl"; exit 1; }
BEFORE="$(sums)"

SB="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/t97.XXXXXX")" || { say "Couldn't make a temp folder."; exit 1; }
trap 'rm -rf "$SB"' EXIT
SH="$SB/home"; SP="$SB/usr"
mkdir -p "$SH/bin" "$SP/bin" "$SP/tmp"
# your own ~/bin is left off the path, so "installed" below only counts the throwaway copy
CLEAN="$(printf '%s' "$PATH" | tr ':' '\n' | grep -vx -e "$HOME/bin" -e "$HOME/bin/" | paste -sd: -)"
sbenv() { env -u XDG_DATA_HOME -u XDG_CONFIG_HOME -u TMUX HOME="$SH" PREFIX="$SP" TMPDIR="$SP/tmp" PATH="$SP/bin:$SH/bin:$CLEAN" T_BRANCH="$BR" "$@"; }
IX="$SH/.local/share/t-launcher/INDEX"
TL="$SP/bin/t-launcher"

# ---------------------------------------------------------------- 1
say ""
say "== 1. Install public 9.7, in a throwaway folder =="
GOT=0
if curl -fsSL "$RAW/install.sh" -o "$SB/install.sh"; then
  out="$(sbenv bash "$SB/install.sh" --addons 2>&1)"; echo "$out" >>"$REP"
  check "install finished"                          has "$out" "Installed!"
  check "t-launcher is 9.7"                         grep -q '^VERSION=9\.7$' "$TL"
  check "t-launcher has no syntax errors"           bash -n "$TL"
  check "add-on list has 13 add-ons"                test "$(grep -c '^name:' "$IX" 2>/dev/null)" -eq 13
  check "every add-on has a group"                  test "$(grep -c '^group:' "$IX" 2>/dev/null)" -eq 13
  want="tdoctor=care cleankey=care storekey=care recentkey=files clipkey=files dropwatch=files
        netkey=net cardkey=net t-t-10=net offset=job talk=power sukey=power boxkey=power"
  got="$(awk '/^name:/{n=$2} /^group:/{print n "=" $2}' "$IX" 2>/dev/null | sort | tr '\n' ' ')"
  check "each add-on is in the right group"         test "$got" = "$(tr -s ' \n' '\n' <<<"$want" | grep . | sort | tr '\n' ' ')"
  check "all 13 add-ons installed"                  test "$(ls "$SH/bin" | wc -l)" -ge 13
  check "public t-launcher updates from main"       grep -q 'T_BRANCH:-main' "$TL"
  check "public install.sh updates from main"       grep -q 'T_BRANCH:-main' "$SB/install.sh"
  [ -x "$TL" ] && GOT=1
else
  bad "couldn't download install.sh from the $BR branch (no connection?)"
fi

if [ "$GOT" = 1 ]; then
  rm -f "$SH/bin/offset"   # one add-on "not installed", to see it counted right

  # -------------------------------------------------------------- 2
  say ""
  say "== 2. t-launcher --addons (plain list) =="
  out="$(sbenv bash "$TL" --addons 2>&1 | plain)"; echo "$out" >>"$REP"
  heads="$(grep -x -e 'Phone care' -e 'Files' -e 'Network and gear' -e 'Job site' -e 'Power user' -e 'Other' <<<"$out" | tr '\n' '|')"
  check "five groups, in order"                     test "$heads" = "Phone care|Files|Network and gear|Job site|Power user|"
  check "no 'Other' group"                          bash -c '! grep -qx Other <<<"$1"' _ "$out"
  check "boxkey listed under Power user"            bash -c 'sed -n "/^Power user$/,\$p" <<<"$1" | grep -q "^  boxkey "' _ "$out"
  check "t-t-10 listed under Network and gear"      bash -c 'sed -n "/^Network and gear$/,/^$/p" <<<"$1" | grep -q "^  t-t-10 "' _ "$out"
  check "storekey listed under Phone care"          bash -c 'sed -n "/^Phone care$/,/^$/p" <<<"$1" | grep -q "^  storekey "' _ "$out"
  check "offset shows 'not yet' (we removed it)"    bash -c 'grep -q "^  offset  *not yet" <<<"$1"' _ "$out"
  check "boxkey shows installed"                    bash -c 'grep -q "^  boxkey  *installed" <<<"$1"' _ "$out"
  check "shows version 9.7"                         has "$out" "t-launcher v9.7 add-ons"

  # -------------------------------------------------------------- 3
  say ""
  say "== 3. MENU → Add-ons, with a pretend picker =="
  # the pretend picker writes down what the menu showed it, then picks from a plan:
  #   1st: tap the "Phone care" name row · 2nd: Esc out of that group · 3rd: Esc out of Add-ons
  FZ="$SB/fz"; mkdir -p "$FZ/bin"; printf '%s\n' grp-care ESC ESC >"$FZ/plan"
  { printf '#!%s\n' "$(command -v bash)"
    cat <<'STUB'
[ "${1:-}" = --version ] && { echo "0.46.0 (pretend)"; exit 0; }
n=$(( $(cat "$FZ/n" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$FZ/n"
in="$(cat)"; printf '%s\n' "$in" >"$FZ/rows.$n"; printf '%s\n' "$@" >"$FZ/args.$n"
k="$(sed -n "${n}p" "$FZ/plan")"
{ [ -z "$k" ] || [ "$k" = ESC ]; } && exit 130
printf '%s\n' "$in" | grep -m1 "^$k"$'\t' || exit 130
STUB
  } >"$FZ/bin/fzf"; chmod +x "$FZ/bin/fzf"
  # t-launcher without its start-up part, then straight into the Add-ons menu
  sed '/^case "\${1:-}" in$/,$d' "$TL" >"$SB/menu-only"; echo 'addons_menu' >>"$SB/menu-only"
  sbenv env FZ="$FZ" PATH="$FZ/bin:$SP/bin:$SH/bin:$CLEAN" bash "$SB/menu-only" </dev/null >>"$REP" 2>&1
  top="$(cut -f1 "$FZ/rows.1" 2>/dev/null | tr '\n' ' ')"; one="$(cut -f1 "$FZ/rows.2" 2>/dev/null | tr '\n' ' ')"
  say "  menu keys: $top"
  check "menu opened, group picked, Esc came back out" test "$(cat "$FZ/n" 2>/dev/null)" = 3
  check "group rows in order"                       bash -c 'g=$(grep -o "grp-[a-z]*" <<<"$1" | tr "\n" " "); [ "$g" = "grp-care grp-files grp-net grp-job grp-power " ]' _ "$top"
  check "each add-on under its group"               bash -c '[[ "$1" == "grp-care tdoctor cleankey storekey grp-files recentkey clipkey dropwatch grp-net netkey cardkey t-t-10 grp-job offset grp-power talk sukey boxkey all " ]]' _ "$top"
  check "Install all add-ons row still there"       has " $top" " all "
  check "group rows count what's installed"       bash -c 'grep -q "Phone care.*3 of 3 installed" <<<"$1" && grep -q "Job site.*0 of 1 installed" <<<"$1"' _ "$(plain <"$FZ/rows.1" 2>/dev/null)"
  check "Phone care alone: just its 3 add-ons"      test "$one" = "tdoctor cleankey storekey "
  check "...with 'Add-ons · Phone care' on top"     grep -qF "Add-ons · Phone care" "$FZ/args.2"
  d="$(sbenv bash "$TL" --describe addon-grp-power 2>&1 | plain | tr '\n' ' ' | tr -s ' ')"; echo "$d" >>"$REP"
  check "group explains itself in the bottom strip" bash -c 'grep -q "In it: talk, sukey, boxkey" <<<"$1"' _ "$d"
  d="$(sbenv bash "$TL" --describe addons 2>&1 | plain | tr '\n' ' ' | tr -s ' ')"
  check "Add-ons row names the groups"              has "$d" "Network and gear"
  d="$(sbenv bash "$TL" --describe addon-boxkey 2>&1 | plain | tr '\n' ' ' | tr -s ' ')"
  check "single add-on still explains itself"       has "$d" "not Docker"

  # -------------------------------------------------------------- 4
  say ""
  say "== 4. t-t-10's own row, and an older 9.6.1 launcher with the new add-on list =="
  check "t-t-10 still has its own MENU row"       grep -q 'row tt10 ' "$TL"
  d="$(sbenv bash "$TL" --describe tt10 2>&1 | plain | tr '\n' ' ' | tr -s ' ')"
  check "...and explains itself"                  has "$d" "most-starred Termux"
  if curl -fsSL "$GH/5ea9d1d/t-launcher" -o "$SB/old961"; then
    d="$(sbenv bash "$SB/old961" --describe addon-storekey 2>&1 | plain | tr '\n' ' ' | tr -s ' ')"
    check "9.6.1 still reads it (ignores the groups)" has "$d" "offers cleankey"
  else
    bad "couldn't download the 9.6.1 launcher to compare"
  fi
fi

# ---------------------------------------------------------------- 5
say ""
say "== 5. Same group code as your full copy =="
norm() { sed -e '/^VERSION=/d' -e '/^RAW_BASE=/d' -e '/^#    recentkey, storekey/d' -e 's/(9\.[47])//g' \
  -e '/http.server 8080/d' -e '/^long: Watches Download/d' "$1"; }   # those two lines are full-only tweaks
export -f norm
if [ -f "$TL" ] && curl -fsSL "$GH/full/t-launcher" -o "$SB/tl-full" && curl -fsSL "$GH/full/addons/INDEX" -o "$SB/ix-full"; then
  check "public t-launcher = your full copy's"      bash -c 'cmp -s <(norm "$1") <(norm "$2")' _ "$TL" "$SB/tl-full"
  check "public add-on list = your full copy's"     bash -c 'cmp -s <(norm "$1") <(norm "$2")' _ "$IX" "$SB/ix-full"
else
  bad "couldn't download your full copy to compare"
fi

# ---------------------------------------------------------------- 6
say ""
say "== 6. Uninstall the throwaway copy =="
if [ -f "$SB/install.sh" ]; then
  printf '#!/bin/bash\necho mine\n' >"$SH/bin/mytool"; chmod +x "$SH/bin/mytool"
  out="$(sbenv bash "$SB/install.sh" --uninstall 2>&1)"; echo "$out" >>"$REP"
  check "uninstall removed t-launcher"              test ! -e "$TL"
  check "uninstall removed the add-ons"             test ! -e "$SH/bin/boxkey"
  check "uninstall kept your own script"            test -f "$SH/bin/mytool"
fi

# ---------------------------------------------------------------- 7
say ""
say "== 7. Your own copy =="
check "your t-launcher and add-ons weren't touched" test "$BEFORE" = "$(sums)"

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
