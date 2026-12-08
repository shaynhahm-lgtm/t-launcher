#!/data/data/com.termux/files/usr/bin/bash
# restore-check.sh — shows what restore.sh brought back. Reads only; changes nothing.
# Paste:  bash -c 'curl -fsSL "$0" | bash' https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full-good-2026-12-07/tools/restore-check.sh
G='\033[1;32m'; Y='\033[1;33m'; C='\033[1;36m'; N='\033[0m'
P="${PREFIX:-/data/data/com.termux/files/usr}"
OKS=0; BAD=()
row() { # row NAME STATUS(0=ok) DETAIL
  if [ "$2" = 0 ]; then printf "${G}✓${N} %-11s %s\n" "$1" "$3"; OKS=$((OKS+1))
  else printf "${Y}✗${N} %-11s %s\n" "$1" "$3"; BAD+=("$1"); fi
}
has() { command -v "$1" >/dev/null 2>&1; }
missing_of() { local m=() x; for x in "$@"; do [ -e "$x" ] || m+=("${x##*/}"); done; echo "${m[*]}"; }

echo -e "${C}== Restore check ==${N}"

# restore run itself
if [ -f "$HOME/restore.log" ]; then
  if grep -q '^restore finished' "$HOME/restore.log"; then row restore 0 "ran to the end"
  else row restore 1 "started but never finished"; fi
else row restore 1 "never ran on this phone"; fi

[ -d "$HOME/storage/downloads" ]; row storage $? "$([ -d "$HOME/storage/downloads" ] && echo 'Download folder reachable' || echo 'no access yet')"

# packages
miss=(); for p in git curl python nodejs tmux fzf zsh nano nmap openssh proot-distro yazi mc gh rsync; do
  dpkg -s "$p" >/dev/null 2>&1 || miss+=("$p"); done
[ ${#miss[@]} -eq 0 ]; row packages $? "$([ ${#miss[@]} -eq 0 ] && echo 'core set all there' || echo "missing: ${miss[*]}")"

# shell
sh_now="$(readlink "$HOME/.termux/shell" 2>/dev/null)"; sh_now="${sh_now##*/}"
z=(); [ "$sh_now" = zsh ] || z+=("not default shell"); [ -d "$HOME/.oh-my-zsh" ] || z+=("no Oh My Zsh")
grep -q '# shayn-restore' "$HOME/.zshrc" 2>/dev/null || z+=("aliases not in .zshrc")
[ -f "$HOME/cheatsheet.txt" ] || z+=("no cheat sheet")
[ ${#z[@]} -eq 0 ]; row zsh $? "$([ ${#z[@]} -eq 0 ] && echo 'default shell, aliases, cheat sheet' || printf '%s, ' "${z[@]}" | sed 's/, $//')"

# private toolkit
if [ -d "$HOME/termux-toolkit/.git" ]; then
  m="$(missing_of "$HOME/bin/apkscan" "$HOME/bin/grab" "$HOME/bin/declutter" "$HOME/bin/toolkit-sync" "$HOME/fieldkit/server.py" "$HOME/appdrop/appdrop.sh")"
  [ -z "$m" ]; row toolkit $? "$([ -z "$m" ] && echo 'Fieldkit, appdrop, apkscan, grab, declutter, toolkit-sync' || echo "downloaded, but missing: $m")"
else row toolkit 1 "not downloaded (GitHub sign-in skipped or failed)"; fi

# t-launcher + add-ons
if [ -x "$P/bin/t-launcher" ]; then
  ver="$(sed -n 's/^VERSION="\{0,1\}\([^" ]*\).*/\1/p' "$P/bin/t-launcher" | head -1)"
  m="$(missing_of "$P/bin/pkgkey" "$P/bin/fkey" "$P/bin/topen" "$P/bin/fmget")"
  [ -z "$m" ]; row t-launcher $? "${ver:-installed}$([ -n "$m" ] && echo ", missing: $m")"
else row t-launcher 1 "not installed"; fi
A=(dropwatch cardkey netkey offset tdoctor clipkey talk sukey cleankey recentkey storekey boxkey)
m="$(missing_of "${A[@]/#/$HOME/bin/}")"; n=$(( ${#A[@]} - $(wc -w <<<"$m") ))
[ -z "$m" ]; row add-ons $? "$n of ${#A[@]}$([ -n "$m" ] && echo ", missing: $m")"

grep -qx 'DEV=1' "$HOME/.config/t-launcher/settings" 2>/dev/null; row "dev mode" $? "$(grep -qx 'DEV=1' "$HOME/.config/t-launcher/settings" 2>/dev/null && echo on || echo off)"

f=(); [ -s "$HOME/flasher/flasher.html" ] || f+=("no page"); grep -q '^flasher()' "$HOME/.zshrc" 2>/dev/null || f+=("no flasher command")
[ ${#f[@]} -eq 0 ]; row flasher $? "$([ ${#f[@]} -eq 0 ] && echo 'page + flasher command' || printf '%s, ' "${f[@]}" | sed 's/, $//')"

# security kit from Dec 7: Secure Front, injscan, the fixed dropwatch, home-screen buttons
s=(); [ -x "$HOME/bin/securefront" ] || s+=("no securefront"); [ -x "$HOME/bin/injscan" ] || s+=("no injscan")
[ -x "$HOME/bin/injscan-web" ] || s+=("no injscan-web")
grep -q '^VERSION="1\.[1-9]' "$HOME/bin/dropwatch" 2>/dev/null || s+=("old dropwatch")
[ ${#s[@]} -eq 0 ]; row security $? "$([ ${#s[@]} -eq 0 ] && echo 'Secure Front, injscan + page, dropwatch 1.1' || printf '%s, ' "${s[@]}" | sed 's/, $//')"
b="$(missing_of "$HOME/.shortcuts/SecureFront" "$HOME/.shortcuts/Scanner")"
[ -z "$b" ]; row buttons $? "$([ -z "$b" ] && echo 'SecureFront + Scanner (Termux:Widget)' || echo "missing: $b")"
SK="$HOME/.local/share/sukey"
if [ -f "$SK/rish" ] && grep -q 'rish\.real' "$SK/rish" 2>/dev/null && [ -f "$SK/rish.real" ] && [ -f "$SK/rish_shizuku.dex" ]; then row sukey 0 "rish set up (runs through sh)"
elif [ -f "$SK/rish" ]; then row sukey 1 "old rish layout: run  sukey version  once"
else row sukey 1 "not set up: start Shizuku, then  sukey setup"; fi

u=0; for d in "$P/var/lib/proot-distro/containers/ubuntu" "$P/var/lib/proot-distro/installed-rootfs/ubuntu"; do [ -d "$d" ] && u=1; done
[ "$u" = 1 ]; row ubuntu $? "$([ "$u" = 1 ] && echo installed || echo 'not installed')"

d=(); has termux-x11 || d+=("termux-x11"); has xfce4-session || d+=("xfce4"); [ -x "$HOME/bin/desk" ] || d+=("desk command")
[ ${#d[@]} -eq 0 ]; row desktop $? "$([ ${#d[@]} -eq 0 ] && echo 'XFCE + desk' || echo "missing: ${d[*]}")"

echo
if [ ${#BAD[@]} -eq 0 ]; then echo -e "${G}Everything is back ($OKS of $OKS).${N}"
else echo -e "${Y}$OKS back, ${#BAD[@]} not:${N} ${BAD[*]}"; echo "Screenshot this and send it to Claude."; fi
