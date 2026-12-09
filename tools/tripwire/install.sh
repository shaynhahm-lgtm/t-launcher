#!/data/data/com.termux/files/usr/bin/bash
# Installs tripwire (honeypot + new-app alarm, part of Secure Front) into ~/bin,
# sets the decoys and starts watching. Safe to run again: it updates and restarts.
set -e
BASE="${TRIPWIRE_BASE:-https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/tripwire}"

say() { printf '\033[1;32m%s\033[0m\n' "$*"; }

need=""
command -v inotifywait >/dev/null 2>&1 || need="$need inotify-tools"
command -v termux-notification >/dev/null 2>&1 || need="$need termux-api"
if [ -n "$need" ] && command -v pkg >/dev/null 2>&1; then
  say "Installing$need..."
  pkg install -y $need >/dev/null 2>&1 || echo "  (couldn't install$need; run: pkg install$need)"
fi

mkdir -p "$HOME/bin"
curl -fsSL "$BASE/tripwire" -o "$HOME/bin/tripwire.new"
mv "$HOME/bin/tripwire.new" "$HOME/bin/tripwire"
chmod 700 "$HOME/bin/tripwire"
command -v termux-fix-shebang >/dev/null 2>&1 && termux-fix-shebang "$HOME/bin/tripwire"

case ":$PATH:" in
  *":$HOME/bin:"*) ;;
  *) [ -n "$PREFIX" ] && ln -sf "$HOME/bin/tripwire" "$PREFIX/bin/tripwire" ;;
esac

# Home-screen button (Termux:Widget), next to SecureFront and Scanner
if [ -d "$HOME/.shortcuts" ] && [ ! -e "$HOME/.shortcuts/Tripwire" ]; then
  printf '#!/data/data/com.termux/files/usr/bin/bash\n"$HOME/bin/tripwire"\n"$HOME/bin/tripwire" alerts 20\n' >"$HOME/.shortcuts/Tripwire"
  chmod 700 "$HOME/.shortcuts/Tripwire"
fi

[ -d "$HOME/storage/downloads" ] || echo "Tip: run termux-setup-storage, then: tripwire replant  (adds the decoy in Download)"

# an older copy that's already watching keeps its old code until restarted
"$HOME/bin/tripwire" stop >/dev/null 2>&1 || true
"$HOME/bin/tripwire" on </dev/null
say "tripwire $("$HOME/bin/tripwire" --version | cut -d' ' -f2) installed."
echo "See an alert fire:  tripwire demo"
