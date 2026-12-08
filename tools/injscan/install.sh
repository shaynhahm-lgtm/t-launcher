#!/data/data/com.termux/files/usr/bin/bash
# Installs injscan (prompt-injection scanner):
#   injscan        the scanner, in ~/bin
#   injscan-web    a scanner page on this phone (paste, pick or drop files)
#   injscan-share  Share -> Termux scans links and files first
# plus 3 practice samples in ~/.injscan/samples. Safe to run again to update.
# Add --no-share to leave Share -> Termux alone.
set -e
BASE="${INJSCAN_BASE:-https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/injscan}"
SAMPLES="1-clean-page.html 2-hidden-text-page.html 3-sneaky-email.txt"
SHARE=1; [ "${1:-}" = --no-share ] && SHARE=0

say() { printf '\033[1;32m%s\033[0m\n' "$*"; }
get() { curl -fsSL "$BASE/$1" -o "$2.new" && mv -f "$2.new" "$2"; }

if ! command -v python3 >/dev/null 2>&1; then
  say "Installing Python (injscan needs it)..."
  pkg install -y python
fi

mkdir -p "$HOME/bin" "$HOME/.injscan/samples"
for f in injscan injscan-web injscan-share; do
  get "$f" "$HOME/bin/$f"
  chmod +x "$HOME/bin/$f"
done
command -v termux-fix-shebang >/dev/null 2>&1 && termux-fix-shebang "$HOME/bin/injscan"
get web.py "$HOME/.injscan/web.py"
get page.html "$HOME/.injscan/page.html"
get share-hook "$HOME/.injscan/share-hook"
for f in $SAMPLES; do get "samples/$f" "$HOME/.injscan/samples/$f"; done

# If ~/bin isn't on PATH, add shortcuts where Termux always looks.
case ":$PATH:" in
  *":$HOME/bin:"*) ;;
  *) [ -n "$PREFIX" ] && for f in injscan injscan-web injscan-share; do ln -sf "$HOME/bin/$f" "$PREFIX/bin/$f"; done ;;
esac

# Restart the scanner page if an older copy is running.
if pgrep -f "$HOME/.injscan/web.py" >/dev/null 2>&1; then
  pkill -f "$HOME/.injscan/web.py"; sleep 0.5
  INJSCAN_NO_OPEN=1 bash "$HOME/bin/injscan-web" >/dev/null 2>&1 </dev/null && echo "Restarted the scanner page."
fi

[ "$SHARE" = 1 ] && bash "$HOME/bin/injscan-share" on

say "injscan $("$HOME/bin/injscan" --version | cut -d' ' -f2) installed."
echo "Scanner page:  injscan-web"
echo "Demo:          injscan --demo"
