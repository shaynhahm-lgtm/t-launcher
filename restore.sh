#!/data/data/com.termux/files/usr/bin/bash
# restore.sh — puts Shayn's Termux back on a fresh install (Lumen, Dec 2026).
# Safe to run again: anything already back is skipped. Log: ~/restore.log
# Paste:  bash -c 'f=$(mktemp); curl -fsSL "$0" -o "$f" && bash "$f"' https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/restore.sh
#   RESTORE_GITHUB=yes|no   answer the GitHub question ahead of time
#   RESTORE_SKIP="desktop ubuntu pip"   leave out the big parts
#   RESTORE_BRANCH=name   rebuild from another saved copy (default below)
# Restore points: branches named full-good-DATE are frozen copies of "full" from a night the phone
# was known good. Their restore.sh defaults to their own branch, so every file comes from that night.

BRANCH="${RESTORE_BRANCH:-full}"
RAW="https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/$BRANCH"
TOOLKIT_REPO="shaynhahm-lgtm/termux-toolkit"
TK="$HOME/termux-toolkit"
LOG="$HOME/restore.log"
G='\033[1;32m'; Y='\033[1;33m'; C='\033[1;36m'; R='\033[1;31m'; N='\033[0m'
say()  { echo -e "\n${C}==>${N} $*"; echo "==> $*" >>"$LOG"; }
ok()   { echo -e "${G}  ✓${N} $*"; BACK+=("$*"); }
miss() { echo -e "${Y}  !${N} $*"; MISSING+=("$*"); }
skipping() { case " ${RESTORE_SKIP:-} " in *" $1 "*) return 0 ;; esac; return 1; }
BACK=(); MISSING=()
export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -o Dpkg::Options::=--force-confnew -o Dpkg::Options::=--force-confdef)
echo "restore started $(date)" >>"$LOG"

if [ -z "$PREFIX" ] || [ ! -d "$PREFIX/bin" ]; then
  echo "This only runs inside Termux."; exit 1
fi
if { : </dev/tty; } 2>/dev/null; then TTY=/dev/tty; else TTY=/dev/stdin; fi
ask() { local a; printf '%b' "$1"; read -r a <"$TTY" || a=""; case "$a" in [Yy]*) return 0 ;; esac; return 1; }

have_pkg() { dpkg -s "$1" >/dev/null 2>&1; }
pkg_get() { # install packages, one at a time if the batch fails; remember failures
  local want=() p
  for p in "$@"; do have_pkg "$p" || want+=("$p"); done
  [ ${#want[@]} -eq 0 ] && return 0
  if ! apt-get install "${APT_OPTS[@]}" "${want[@]}" </dev/null >>"$LOG" 2>&1; then
    for p in "${want[@]}"; do
      have_pkg "$p" && continue
      apt-get install "${APT_OPTS[@]}" "$p" </dev/null >>"$LOG" 2>&1 || PKG_FAILED+=("$p")
    done
  fi
}
PKG_FAILED=()

echo -e "${G}Restoring your Termux.${N} This takes a while (20 to 40 minutes with the desktop)."
echo "Keep Termux open and the screen on. You can run this again any time; it picks up where it left off."

# ---------------------------------------------------------------- 1. storage
say "Phone storage access"
if [ -d "$HOME/storage/downloads" ]; then ok "Storage access (already on)"
else
  echo "  Android will ask to let Termux see your files. Tap Allow."
  termux-setup-storage
  for _ in $(seq 1 30); do [ -d "$HOME/storage/downloads" ] && break; sleep 1; done
  if [ -d "$HOME/storage/downloads" ]; then ok "Storage access"; else miss "Storage access (run termux-setup-storage and tap Allow)"; fi
fi

# ---------------------------------------------------------------- 2. update
say "Updating Termux (details in ~/restore.log)"
pkg update -y </dev/null >>"$LOG" 2>&1 || apt-get update >>"$LOG" 2>&1
apt-get upgrade "${APT_OPTS[@]}" </dev/null >>"$LOG" 2>&1 || apt-get -f install "${APT_OPTS[@]}" </dev/null >>"$LOG" 2>&1
pkg_get x11-repo tur-repo
apt-get update >>"$LOG" 2>&1
pkg_get git curl wget rsync gh
ok "Termux updated"

# ---------------------------------------------------------------- 3. private toolkit (asks first)
say "Your private toolkit on GitHub (Fieldkit pages, appdrop, apkscan, grab, settings)"
WANT_GH="${RESTORE_GITHUB:-}"
if [ -d "$TK/.git" ]; then WANT_GH=yes
elif [ -z "$WANT_GH" ]; then
  echo "  It's a private repo, so this phone has to sign in to GitHub once."
  echo "  You'll get a code: approve it on the GitHub page that opens. Nothing else changes on your account."
  if ask "  Sign in to GitHub now? (y/n) "; then WANT_GH=yes; else WANT_GH=no; fi
fi
TK_OK=""
if [ "$WANT_GH" = yes ]; then
  if ! gh auth status -h github.com >/dev/null 2>&1; then
    echo "  Copy the code it shows, then press Enter to open GitHub."
    BROWSER=termux-open-url gh auth login -h github.com -p https -w <"$TTY" || true
  fi
  if gh auth status -h github.com >/dev/null 2>&1; then
    gh auth setup-git >>"$LOG" 2>&1
    if [ -d "$TK/.git" ]; then git -C "$TK" pull -q --ff-only >>"$LOG" 2>&1 || true
    else gh repo clone "$TOOLKIT_REPO" "$TK" >>"$LOG" 2>&1 || true
    fi
    if [ -f "$TK/install.sh" ] && [ -d "$TK/home" ]; then TK_OK=1; ok "Private toolkit downloaded"
    else miss "Private toolkit (couldn't download it; see ~/restore.log)"; fi
  else
    miss "Private toolkit (GitHub sign-in didn't finish; run this again to retry)"
  fi
else
  miss "Private toolkit (you skipped the GitHub sign-in; run this again to get it)"
fi

# ---------------------------------------------------------------- 4. packages
say "Installing your packages"
CORE="python nodejs tmux fzf zsh nano nmap openssh termux-api termux-tools termux-services proot-distro
 yazi mc jq ripgrep fd eza bat zoxide fastfetch file unzip unar micro ranger broot lf nnn vifm
 imagemagick ffmpegthumbnailer poppler chafa inotify-tools lsof net-tools inetutils procps psmisc
 dos2unix mandoc git-extras xxhash dialog php starship"
pkg_get $CORE
if [ -n "$TK_OK" ] && [ -s "$TK/packages.txt" ]; then
  # everything else you had in October, except root-only bits
  EXTRA="$(grep -vxE 'root-repo|tsu|python2|lib.*|termux-core|termux-keyring|termux-licenses|termux-am.*|.*-icd-.*|opencl-vendor-driver' "$TK/packages.txt" | tr '\n' ' ')"
  skipping desktop && EXTRA="$(echo " $EXTRA " | sed -E 's/ (xfce4|firefox|termux-x11-nightly|papirus-icon-theme|pulseaudio|virglrenderer-android) / /g')"
  pkg_get $EXTRA
fi
if [ ${#PKG_FAILED[@]} -eq 0 ]; then ok "Packages"; else miss "These packages didn't install: ${PKG_FAILED[*]}"; fi

# ---------------------------------------------------------------- 5. your files from the toolkit
if [ -n "$TK_OK" ]; then
  say "Putting back your files from the toolkit (old copies go to ~/.toolkit-backup)"
  # Left out on purpose: the old .zshrc (a new one is written below), the old launcher copies
  # (t-launcher 9.6-full replaces them), a vim swap file, and the old termux.properties (it had a typo).
  rsync -a --backup --backup-dir="$HOME/.toolkit-backup/$(date +%Y%m%d-%H%M%S)" \
    --exclude '/.zshrc' --exclude '/termux-launcher.sh*' --exclude '/downloads/' --exclude '/t-launcher/' \
    --exclude '*.swp' --exclude '/.termux/termux.properties' --exclude '/.termux/.#*' --exclude '/.termux/shell' \
    "$TK/home/" "$HOME/" >>"$LOG" 2>&1 && ok "Your ~/bin tools, Fieldkit pages, appdrop, Termux colors and font, yazi and mc settings" \
    || miss "Your toolkit files (copy failed; see ~/restore.log)"
  cp -f "$TK/home/.zshrc" "$HOME/.zshrc.october" 2>/dev/null
  # The old boot script started a plain web server, which blocked Fieldkit's own server (and its saving)
  if [ -f "$HOME/fieldkit/server.py" ] && [ -d "$HOME/.termux/boot" ]; then
    printf '#!%s/bin/sh\ncd "$HOME/fieldkit" && nohup python3 "$HOME/fieldkit/server.py" >"$HOME/fieldkit.log" 2>&1 &\n' "$PREFIX" \
      >"$HOME/.termux/boot/start-fieldkit.sh"
  fi
  chmod +x "$HOME"/bin/* "$HOME"/appdrop/*.sh "$HOME"/.termux/boot/* 2>/dev/null
fi

# ---------------------------------------------------------------- 6. shell: zsh, oh-my-zsh, aliases, cheat sheet
say "Shell: zsh, your aliases, cheat sheet, tmux keys"
if [ ! -d "$HOME/.oh-my-zsh" ]; then
  f="$(mktemp)"
  if curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh -o "$f"; then
    RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh "$f" --unattended >>"$LOG" 2>&1
  fi
  rm -f "$f"
fi
[ -d "$HOME/.oh-my-zsh" ] && ok "Oh My Zsh (agnoster theme)" || miss "Oh My Zsh (zsh still works, just a plain prompt)"

ZRC="$HOME/.zshrc"
[ -f "$ZRC" ] && ! grep -q '# shayn-restore' "$ZRC" && cp "$ZRC" "$HOME/.zshrc.before-restore"
cat >"$ZRC" <<'ZSHRC'
# shayn-restore: written by restore.sh (Dec 2026). Your October one is in ~/.zshrc.october
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="agnoster"
plugins=(git)
[ -f "$ZSH/oh-my-zsh.sh" ] && source "$ZSH/oh-my-zsh.sh"

export EDITOR=nano VISUAL=nano
export SSL_CERT_FILE="$PREFIX/etc/tls/cert.pem"
export PATH="$HOME/bin:$HOME/appdrop/bin:$HOME/.local/bin:$PATH"

# --- cheat sheet aliases ---
alias update='pkg update -y && pkg upgrade -y'
alias py='python'
alias serve='python -m http.server 8080 --bind 127.0.0.1'   # this phone only, not the whole Wi-Fi
myip() { echo "Phone: $(ifconfig 2>/dev/null | awk '/inet / && $2 != "127.0.0.1" {print $2; exit}')"; echo "Internet: $(curl -fsS --max-time 5 https://ifconfig.me 2>/dev/null || echo offline)"; }
alias ubuntu='proot-distro login ubuntu'
alias startssh='sshd && echo "SSH is on, port 8022"'
alias stopssh='pkill sshd && echo "SSH is off"'
alias t='tmux'
alias ta='tmux attach'
alias tls='tmux ls'
alias cheat='cat ~/cheatsheet.txt'

# --- Fieldkit ---
if [ -f "$HOME/fieldkit/server.py" ]; then
  alias fieldkit='cd ~/fieldkit && (pgrep -f "fieldkit/server.py" >/dev/null || python3 $HOME/fieldkit/server.py >/dev/null 2>&1 &) && termux-open-url http://localhost:8080/'
  pgrep -f "fieldkit/server.py" >/dev/null 2>&1 || (cd ~/fieldkit && nohup python3 "$HOME/fieldkit/server.py" >~/fieldkit.log 2>&1 &)
fi
[ -x "$HOME/appdrop/appdrop.sh" ] && alias appdrop="$HOME/appdrop/appdrop.sh"
# Cardputer flasher: serves ~/flasher on port 8090 and opens it in the browser
flasher() {
  [ -f "$HOME/flasher/flasher.html" ] || { echo "No flasher page yet. Run the restore paste again."; return 1; }
  pgrep -f "http.server 8090" >/dev/null 2>&1 || (cd "$HOME/flasher" && nohup python3 -m http.server 8090 --bind 127.0.0.1 >"$HOME/flasher.log" 2>&1 &)
  sleep 2; termux-open-url "http://localhost:8090/flasher.html"
}
[ -f "$HOME/.config/broot/launcher/bash/br" ] && source "$HOME/.config/broot/launcher/bash/br"
command -v zoxide >/dev/null && eval "$(zoxide init zsh)"

# dropwatch autostart (you had this before)
[ -x "$HOME/bin/dropwatch" ] && "$HOME/bin/dropwatch" start --quiet 2>/dev/null

# tripwire autostart (honeypot + new-app alarm)
[ -x "$HOME/bin/tripwire" ] && "$HOME/bin/tripwire" on --quiet
ZSHRC
ok "Your aliases: update, py, serve, myip, ubuntu, startssh, stopssh, t, ta, tls, cheat, flasher"

cat >"$HOME/cheatsheet.txt" <<'CHEAT'
=== TERMUX CHEAT SHEET ===
DAILY USE:  update = update all packages   py = Python   serve = web server port 8080 (this phone only)   myip = your IP
LINUX:      ubuntu = enter Ubuntu   exit = leave Ubuntu   desk = XFCE desktop in Termux:X11
SSH:        startssh = start SSH (port 8022)   stopssh = stop SSH
TMUX:       t = open tmux   ta = attach   tls = list sessions
            Ctrl+b |  split side by side   Ctrl+b -  split top/bottom   Ctrl+b arrows  move between panes
NETWORKING: nmap = scan networks   ssh = connect remote   netkey = network scanner menu
LAUNCHER:   t-launcher = color-coded file launcher   pkgkey   fkey   cheat = this sheet
TOP 10:     t-t-10 = Termux top 10 (fresh daily)   t-t-10 save 3 = save #3 to a file   t-t-10 pull 3 = its code as a .zip
CARDPUTER:  flasher = open the Cardputer flasher page (plug the Cardputer in with USB-C first)
SECURITY:   securefront = phone privacy check   injscan-web = AI-trick scanner page   injscan --demo
            tripwire = decoy passwords + new-app alarm   tripwire demo   tripwire alerts   tripwire peek
            sukey = Shizuku powers (Shizuku app must be started)   dropwatch pending / approve
BACKUP:     toolkit-sync = save your setup to your private GitHub toolkit
CHEAT
ok "Cheat sheet (type: cheat)"

TMC="$HOME/.tmux.conf"
grep -q '# shayn-restore' "$TMC" 2>/dev/null || cat >>"$TMC" <<'TMUX'
# shayn-restore: split keys
bind | split-window -h -c "#{pane_current_path}"
bind - split-window -v -c "#{pane_current_path}"
set -g mouse on
TMUX
ok "tmux split keys (Ctrl+b | and Ctrl+b -)"

mkdir -p "$HOME/.termux"
cat >"$HOME/.termux/termux.properties" <<'PROPS'
extra-keys = [ \
  ['ESC','TAB','CTRL','ALT','-','LEFT','DOWN','RIGHT','UP'], \
  ['PAGE_UP','PAGE_DOWN','HOME','END','/','|','ENTER'] \
]
PROPS
termux-reload-settings >/dev/null 2>&1
ok "Extra keys row"

if command -v zsh >/dev/null; then chsh -s zsh >>"$LOG" 2>&1 && ok "zsh is your shell again"; else miss "zsh"; fi

# ---------------------------------------------------------------- 7. t-launcher, your full copy
say "t-launcher (your full copy, every add-on)"
f="$(mktemp)"
KEEPMOD=0   # dev mode already on: like t-launcher's own Update, leave files you changed alone
[ -x "$PREFIX/bin/t-launcher" ] && [ "$(bash "$PREFIX/bin/t-launcher" --dev status 2>/dev/null)" = on ] && KEEPMOD=1
if curl -fsSL "$RAW/install.sh" -o "$f" && T_BRANCH="$BRANCH" T_KEEP_MODIFIED="$KEEPMOD" bash "$f" --addons </dev/null >>"$LOG" 2>&1; then
  ok "t-launcher full + add-ons: $(ls "$HOME/bin" 2>/dev/null | grep -xE 'dropwatch|cardkey|netkey|offset|tdoctor|clipkey|talk|sukey|cleankey|recentkey|storekey|boxkey|t-t-10' | tr '\n' ' ')"
else
  miss "t-launcher (install failed; see ~/restore.log)"
fi
rm -f "$f"
if [ -x "$PREFIX/bin/t-launcher" ]; then
  [ "$(bash "$PREFIX/bin/t-launcher" --dev status 2>/dev/null)" = on ] \
    || bash "$PREFIX/bin/t-launcher" --dev on </dev/null >>"$LOG" 2>&1
  if [ "$(bash "$PREFIX/bin/t-launcher" --dev status 2>/dev/null)" = on ]; then ok "t-launcher dev mode is on"
  else miss "Dev mode (run: t-launcher --dev on)"; fi
fi

# ---------------------------------------------------------------- 7b. Cardputer flasher page
say "Cardputer flasher page"
mkdir -p "$HOME/flasher"
if curl -fsSL "$RAW/tools/flasher.html" -o "$HOME/flasher/flasher.html.part" && [ -s "$HOME/flasher/flasher.html.part" ]; then
  mv -f "$HOME/flasher/flasher.html.part" "$HOME/flasher/flasher.html"; ok "Cardputer flasher (type: flasher)"
else
  rm -f "$HOME/flasher/flasher.html.part"; miss "Cardputer flasher page (download failed; run this again)"
fi

# ---------------------------------------------------------------- 7c. sukey's rish, dropwatch
# rish only starts through sh on this phone, so sukey 1.1 keeps it as rish.real behind a small
# wrapper; running sukey once turns an older copy into that. After a wipe there is no rish yet:
# it comes from the Shizuku app, so that part is "sukey setup" once Shizuku is installed and started.
say "sukey (Shizuku) and dropwatch"
if [ -x "$HOME/bin/sukey" ]; then
  bash "$HOME/bin/sukey" version </dev/null >>"$LOG" 2>&1
  SK="$HOME/.local/share/sukey"
  if [ -f "$SK/rish" ] && grep -q 'rish\.real' "$SK/rish" 2>/dev/null && [ -f "$SK/rish_shizuku.dex" ]; then ok "sukey's rish (runs through sh)"
  else miss "sukey: install Shizuku, tap Start in it, then run: sukey setup"; fi
fi
# A dropwatch from before this restore keeps running its old code until restarted
if [ -x "$HOME/bin/dropwatch" ] && "$HOME/bin/dropwatch" status 2>/dev/null </dev/null | grep -q 'is.*running'; then
  "$HOME/bin/dropwatch" restart </dev/null >>"$LOG" 2>&1 && ok "dropwatch restarted on the new version"
fi

# ---------------------------------------------------------------- 7d. Secure Front + injscan, home-screen buttons
say "Secure Front and the AI-trick scanner (injscan)"
SEC_OK=1
f="$(mktemp)"
if curl -fsSL "$RAW/tools/injscan/install.sh" -o "$f" \
   && INJSCAN_BASE="$RAW/tools/injscan" bash "$f" </dev/null >>"$LOG" 2>&1; then
  ok "injscan + scanner page (type: injscan-web) + Share to scan"
else SEC_OK=""; miss "injscan (install failed; see ~/restore.log)"; fi
if curl -fsSL "$RAW/tools/securefront/install.sh" -o "$f" \
   && SECUREFRONT_BASE="$RAW/tools/securefront" bash "$f" </dev/null >>"$LOG" 2>&1; then
  ok "Secure Front (type: securefront)"
else SEC_OK=""; miss "Secure Front (install failed; see ~/restore.log)"; fi
if curl -fsSL "$RAW/tools/tripwire/install.sh" -o "$f" \
   && TRIPWIRE_BASE="$RAW/tools/tripwire" bash "$f" </dev/null >>"$LOG" 2>&1; then
  ok "tripwire: decoy passwords + new-app alarm (type: tripwire)"
else miss "tripwire (install failed; see ~/restore.log)"; fi
rm -f "$f"
# Termux:Widget buttons. A button you already have is left as it is.
mkdir -p "$HOME/.shortcuts"
for b in SecureFront:securefront Scanner:injscan-web Tripwire:tripwire; do
  name="${b%%:*}"; cmd="$HOME/bin/${b#*:}"
  [ -e "$HOME/.shortcuts/$name" ] && continue
  [ -x "$cmd" ] || continue
  printf '#!/data/data/com.termux/files/usr/bin/bash\n%s\n' "$cmd" >"$HOME/.shortcuts/$name" && chmod 700 "$HOME/.shortcuts/$name"
done
if [ -x "$HOME/.shortcuts/SecureFront" ] && [ -x "$HOME/.shortcuts/Scanner" ]; then
  ok "Home-screen buttons SecureFront and Scanner (add the Termux:Widget widget to see them)"
else miss "Home-screen buttons (run this again after Secure Front and injscan install)"; fi

# ---------------------------------------------------------------- 8. Ubuntu
if ! skipping ubuntu; then
  say "Ubuntu (proot-distro)"
  if proot-distro login ubuntu -- true >/dev/null 2>&1; then ok "Ubuntu (already there)"
  elif proot-distro install ubuntu </dev/null >>"$LOG" 2>&1; then ok "Ubuntu"
  else miss "Ubuntu (run: proot-distro install ubuntu)"; fi
fi

# ---------------------------------------------------------------- 9. desktop
if ! skipping desktop; then
  say "XFCE desktop for Termux:X11 (big download)"
  pkg_get termux-x11-nightly xfce4 pulseaudio dbus
  mkdir -p "$HOME/bin"
  cat >"$HOME/bin/desk" <<'DESK'
#!/data/data/com.termux/files/usr/bin/bash
# desk: XFCE desktop in the Termux:X11 app. Close it with: desk stop
if [ "$1" = stop ]; then pkill -f xfce4-session; pkill -f termux-x11; pkill -f pulseaudio; exit 0; fi
command -v termux-x11 >/dev/null || { echo "Needs: pkg install x11-repo termux-x11-nightly xfce4"; exit 1; }
pkill -f termux-x11 2>/dev/null
pulseaudio --start --exit-idle-time=-1 >/dev/null 2>&1
termux-x11 :0 >/dev/null 2>&1 &
sleep 2
am start --user 0 -n com.termux.x11/com.termux.x11.MainActivity >/dev/null 2>&1
export DISPLAY=:0 PULSE_SERVER=127.0.0.1
dbus-launch --exit-with-session xfce4-session >/dev/null 2>&1 &
echo "Desktop starting in the Termux:X11 app. Stop it with: desk stop"
DESK
  chmod +x "$HOME/bin/desk"
  if command -v xfce4-session >/dev/null && command -v termux-x11 >/dev/null; then ok "Desktop + desk command (needs the Termux:X11 app)"
  else miss "Desktop packages (see ~/restore.log)"; fi
fi

# ---------------------------------------------------------------- 10. pip packages
if [ -n "$TK_OK" ] && [ -s "$TK/pip-packages.txt" ] && ! skipping pip && command -v pip >/dev/null; then
  say "Python packages you had (each gets up to 10 minutes)"
  PIP_FAILED=()
  while read -r p; do
    [ -z "$p" ] && continue
    case "$p" in proot-distro|udocker|ranger-fm) continue ;; esac   # those come from pkg instead
    pip show "$p" >/dev/null 2>&1 && continue
    timeout 600 pip install "$p" </dev/null >>"$LOG" 2>&1 \
      || timeout 600 pip install --no-deps "$p" </dev/null >>"$LOG" 2>&1 || PIP_FAILED+=("$p")
  done <"$TK/pip-packages.txt"
  if [ ${#PIP_FAILED[@]} -eq 0 ]; then ok "Python packages"; else miss "Python packages that didn't install: ${PIP_FAILED[*]}"; fi
fi

# zsh stays the shell (on Dec 7 fish had taken over)
if command -v zsh >/dev/null && [ "$(readlink "$HOME/.termux/shell" 2>/dev/null)" != "$(command -v zsh)" ]; then chsh -s zsh >>"$LOG" 2>&1; fi

# ---------------------------------------------------------------- summary
echo
echo -e "${G}========== RESTORE SUMMARY ==========${N}"
echo -e "${G}Back:${N}"; printf '  ✓ %s\n' "${BACK[@]}"
if [ ${#MISSING[@]} -gt 0 ]; then echo -e "${Y}Needs another look:${N}"; printf '  ! %s\n' "${MISSING[@]}"; fi
echo -e "${C}Apps to install yourself (from GitHub or F-Droid, not Play Store):${N} Termux:API, Termux:X11, Termux:Boot (Fieldkit + dropwatch at startup), Termux:Widget (SecureFront and Scanner buttons), Shizuku (start it, then run: sukey setup)"
echo -e "${C}Not saved anywhere, so not back:${N} files you had in Termux after Oct 13 that weren't in t-launcher, numbers you typed into Fieldkit, AppImages in appdrop, your Ubuntu's insides"
echo -e "\nClose Termux all the way and open it again. Then type: ${G}cheat${N}"
echo "restore finished $(date)" >>"$LOG"
