#!/data/data/com.termux/files/usr/bin/bash
# Installs injscan (prompt-injection scanner) into ~/bin, plus 3 practice
# samples in ~/.injscan/samples. Safe to run again to update.
set -e
BASE="${INJSCAN_BASE:-https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/injscan}"
SAMPLES="1-clean-page.html 2-hidden-text-page.html 3-sneaky-email.txt"

say() { printf '\033[1;32m%s\033[0m\n' "$*"; }

if ! command -v python3 >/dev/null 2>&1; then
  say "Installing Python (injscan needs it)..."
  pkg install -y python
fi

mkdir -p "$HOME/bin" "$HOME/.injscan/samples"
curl -fsSL "$BASE/injscan" -o "$HOME/bin/injscan.new"
mv "$HOME/bin/injscan.new" "$HOME/bin/injscan"
chmod +x "$HOME/bin/injscan"
command -v termux-fix-shebang >/dev/null 2>&1 && termux-fix-shebang "$HOME/bin/injscan"

for f in $SAMPLES; do
  curl -fsSL "$BASE/samples/$f" -o "$HOME/.injscan/samples/$f"
done

# If ~/bin isn't on PATH, add a shortcut where Termux always looks.
case ":$PATH:" in
  *":$HOME/bin:"*) ;;
  *) [ -n "$PREFIX" ] && ln -sf "$HOME/bin/injscan" "$PREFIX/bin/injscan" ;;
esac

say "injscan $("$HOME/bin/injscan" --version | cut -d' ' -f2) installed."
echo "Try it:  injscan --demo"
