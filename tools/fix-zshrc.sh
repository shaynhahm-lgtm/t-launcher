#!/data/data/com.termux/files/usr/bin/bash
# fix-zshrc.sh — puts restore.sh's ~/.zshrc back (your aliases + the flasher command) after
# something copied your old October one over it. Lines you added yourself are kept at the end.
# Your current one is saved first as ~/.zshrc.before-fix-<date>.
# Paste:  bash -c 'curl -fsSL "$0" | bash' https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/fix-zshrc.sh
RAW="https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full"
ZRC="$HOME/.zshrc"; OCT="$HOME/termux-toolkit/home/.zshrc"
G='\033[1;32m'; Y='\033[1;33m'; N='\033[0m'
new="$(mktemp)"; rs="$(mktemp)"; trap 'rm -f "$new" "$rs"' EXIT

curl -fsSL "$RAW/restore.sh" -o "$rs" || { echo -e "${Y}Couldn't download (no connection?). Nothing changed.${N}"; exit 1; }
sed -n "/^cat >\"\$ZRC\" <<'ZSHRC'\$/,/^ZSHRC\$/p" "$rs" | sed '1d;$d' >"$new"
grep -q '# shayn-restore' "$new" && grep -q '^flasher()' "$new" \
  || { echo -e "${Y}Got an unexpected file. Nothing changed.${N}"; exit 1; }

if [ -f "$ZRC" ]; then
  if grep -q '# shayn-restore' "$ZRC" && grep -q '^flasher()' "$ZRC"; then
    echo -e "${G}Your .zshrc already has your aliases and the flasher command. Nothing changed.${N}"; exit 0
  fi
  cp "$ZRC" "$HOME/.zshrc.before-fix-$(date +%Y%m%d-%H%M%S)"
  # Keep lines you added yourself: not blank, not comments, not in the October copy, not already in the new one,
  # and not the old t-launcher alias (it pointed at the old October launcher).
  known="$(mktemp)"; cat "$new" >"$known"; [ -f "$OCT" ] && cat "$OCT" >>"$known"
  mine="$(grep -v -e '^[[:space:]]*$' -e '^[[:space:]]*#' -e 'alias t-launcher=' -e '# t-launcher path$' "$ZRC" | grep -vxFf "$known")"
  rm -f "$known"
  if [ -n "$mine" ]; then printf '\n# kept from your .zshrc\n%s\n' "$mine" >>"$new"; fi
fi
cp "$new" "$ZRC"
echo -e "${G}Fixed.${N} Your aliases and the flasher command are back in ~/.zshrc."
[ -n "$mine" ] && { echo "Kept these lines you had added:"; printf '%s\n' "$mine" | sed 's/^/  /'; }
echo "Close Termux all the way and open it again, then type: cheat"
