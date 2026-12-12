#!/data/data/com.termux/files/usr/bin/bash
# t-t-10 phone test (Dec 12): Termux top 10 on the full branch
# Run it in Termux (one paste, from the chat).
#
# 1. Installs t-launcher full + t-t-10 in a throwaway folder and checks the menu row
# 2. Built-in list with no internet
# 3. Fresh list from GitHub: 10 entries, no attack tools, NEW marks next time
# 4. Save one's details to a file, pull the smallest one's code as a .zip (checked, never unpacked)
# 5. Checks that your real t-launcher wasn't touched
#
# Everything lands in a temp folder that is deleted at the end; only the report is kept,
# in Download. Nothing here pushes, posts or installs anything for real.

BR="${T_BRANCH:-full}"
RAW="https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/$BR"
OUT="$HOME/storage/downloads"; { [ -d "$OUT" ] && [ -w "$OUT" ]; } || OUT="$HOME"
REP="$OUT/t-t-10-test-report.txt"
PASS=0; FAIL=0; FAILED=""
: > "$REP"
say()  { printf '%s\n' "$*" | tee -a "$REP"; }
ok()   { PASS=$((PASS + 1)); say "  PASS  $*"; }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED
   - $*"; say "  FAIL  $*"; }
check(){ local what="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
has()  { grep -qF -- "$2" <<<"$1"; }
sums() { sha256sum "$PREFIX/bin/t-launcher" "$HOME/bin/t-t-10" 2>/dev/null; }

say "t-t-10 phone test · $(date '+%Y-%m-%d %H:%M') · branch $BR"
say "Device: $(getprop ro.product.model 2>/dev/null) · Android $(getprop ro.build.version.release 2>/dev/null)"
command -v curl >/dev/null || { say "Needs curl first:  pkg install curl"; exit 1; }
if ! command -v jq >/dev/null && ! command -v python3 >/dev/null; then
  say "Installing jq (t-t-10 reads GitHub's answer with it)"; pkg install -y jq >/dev/null 2>&1
fi
BEFORE="$(sums)"

SB="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/tt10.XXXXXX")" || { say "Couldn't make a temp folder."; exit 1; }
trap 'rm -rf "$SB"' EXIT
SH="$SB/home"; SP="$SB/usr"
mkdir -p "$SH/bin" "$SP/bin" "$SP/tmp" "$SH/.config/t-launcher"
sbenv() { env -u XDG_DATA_HOME -u XDG_CONFIG_HOME -u XDG_CACHE_HOME HOME="$SH" PREFIX="$SP" TMPDIR="$SP/tmp" PATH="$SP/bin:$SH/bin:$PATH" T_BRANCH="$BR" "$@"; }
TT="$SH/bin/t-t-10"; DLD="$SB/dl"

say ""
say "== 1. Install t-launcher $BR + t-t-10, in a throwaway folder =="
if curl -fsSL "$RAW/install.sh" -o "$SB/install.sh"; then
  out="$(sbenv bash "$SB/install.sh" --addons t-t-10 2>&1)"; echo "$out" >>"$REP"
  check "install finished"                          has "$out" "Installed!"
  check "t-t-10 was installed"                      test -x "$TT"
  check "t-t-10 is in the add-on index"             grep -q '^name: t-t-10$' "$SH/.local/share/t-launcher/INDEX"
  check "menu has the t-t-10 row"                   grep -q 'row tt10 ' "$SP/bin/t-launcher"
  d="$(sbenv bash "$SP/bin/t-launcher" --describe tt10 2>&1)"
  check "menu row explains itself"                  has "$d" "most-starred"
  a="$(sbenv bash "$SP/bin/t-launcher" --addons 2>&1)"
  check "Add-ons list shows t-t-10 under Network"   has "$a" "t-t-10"
else
  bad "couldn't download install.sh from the $BR branch"
fi

if [ -x "$TT" ]; then
  say ""
  say "== 2. Built-in list, no internet =="
  o="$(sbenv env TT10_API=http://127.0.0.1:9 TT10_OUT="$DLD" bash "$TT" list 2>&1)"; echo "$o" >>"$REP"
  check "built-in list shows"                       has "$o" "Built-in list"
  check "it has 10 entries"                         test "$(grep -c '^ *[0-9]*\. ' <<<"$o")" -eq 10

  say ""
  say "== 3. Fresh list from GitHub =="
  o="$(sbenv env TT10_OUT="$DLD" bash "$TT" refresh 2>&1)"; echo "$o" >>"$REP"
  check "refresh worked"                            has "$o" "From GitHub"
  check "it has 10 entries"                         test "$(grep -c '^ *[0-9]*\. ' <<<"$o")" -eq 10
  check "no attack tools on it"                     bash -c '! grep -qiE "brute|phish|ddos|bomber|hack" "$0"' "$SH/.cache/t-t-10/list.tsv"
  check "Termux's own build repos left out"         bash -c '! grep -qE "^termux/(termux-app|termux-packages)	" "$0"' "$SH/.cache/t-t-10/list.tsv"
  say "  Today's top 10:"; sed -n 's/^\( *[0-9]*\. .*\)/    \1/p' <<<"$o" | sed 's/\x1b\[[0-9;]*m//g' | tee -a "$REP"
  head -n 8 "$SH/.cache/t-t-10/list.tsv" | awk -F'\t' '{ print $1 "\t1\t2026-01-01\tmain\t1\t-\tx" }' >"$SH/.cache/t-t-10/list.prev.tsv"
  o="$(sbenv env TT10_OUT="$DLD" bash "$TT" list 2>&1)"
  check "NEW marks ones that just made the list"    test "$(grep -c ' NEW' <<<"$o")" -eq 2

  say ""
  say "== 4. Save and pull =="
  o="$(sbenv env TT10_OUT="$DLD" bash "$TT" save 1 2>&1)"; echo "$o" >>"$REP"
  f="$(ls "$DLD"/*.txt 2>/dev/null | head -1)"
  check "save 1 wrote a .txt"                       test -s "$f"
  check "the .txt has the page link"                grep -q 'https://github.com/' "$f"
  n="$(awk -F'\t' '{ print NR "\t" $5 }' "$SH/.cache/t-t-10/list.tsv" | sort -t$'\t' -k2 -n | head -1 | cut -f1)"
  say "  (pulling #$n, the smallest one on the list)"
  o="$(sbenv env TT10_OUT="$DLD" bash "$TT" pull "$n" yes 2>&1)"; echo "$o" >>"$REP"
  z="$(ls "$DLD"/*.zip 2>/dev/null | head -1)"
  check "pull $n saved a .zip"                      test -s "$z"
  if command -v unzip >/dev/null; then check "the .zip is a good zip" unzip -tq "$z"
  else check "the .zip looks like a zip"            bash -c '[ "$(head -c 2 "$0")" = PK ]' "$z"; fi
  check "nothing was unpacked next to it"           test "$(ls -A "$DLD" | wc -l)" -le 2
  o="$(sbenv env TT10_OUT="$DLD" bash "$TT" save 11 2>&1)"
  check "a wrong number is refused"                 has "$o" "1 to 10"
  o="$(sbenv env TT10_OUT="$DLD" bash "$TT" savelist 2>&1)"
  check "save the whole list"                       bash -c 'ls "$0"/termux-top-10-*.txt' "$DLD"
fi

say ""
say "== 5. Your real setup =="
check "your t-launcher and ~/bin were not touched" test "$BEFORE" = "$(sums)"
say ""
say "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -gt 0 ] && say "Failed:$FAILED"
say "Report: ${REP/#$HOME/\~}"
[ "$FAIL" -eq 0 ] && say "All good. To get it for real: t-launcher → MENU → Update t-launcher, then MENU → t-t-10."
exit 0
