#!/data/data/com.termux/files/usr/bin/bash
# Installs Secure Front (look-only security kit) into ~/bin, grabs the
# spyware name list, and makes sure injscan is there too. Safe to run again.
set -e
BASE="${SECUREFRONT_BASE:-https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/securefront}"
INJ="https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/injscan/install.sh"

say() { printf '\033[1;32m%s\033[0m\n' "$*"; }

if ! command -v python3 >/dev/null 2>&1; then
  say "Installing Python (Secure Front needs it)..."
  pkg install -y python
fi
# aapt lets the check show real app names next to package names. Optional.
if ! command -v aapt >/dev/null 2>&1; then
  say "Installing aapt (shows app names)..."
  pkg install -y aapt >/dev/null 2>&1 || echo "  (aapt didn't install; you'll see package names only)"
fi

mkdir -p "$HOME/bin" "$HOME/.securefront"
curl -fsSL "$BASE/securefront" -o "$HOME/bin/securefront.new"
mv "$HOME/bin/securefront.new" "$HOME/bin/securefront"
chmod +x "$HOME/bin/securefront"
command -v termux-fix-shebang >/dev/null 2>&1 && termux-fix-shebang "$HOME/bin/securefront"

case ":$PATH:" in
  *":$HOME/bin:"*) ;;
  *) [ -n "$PREFIX" ] && ln -sf "$HOME/bin/securefront" "$PREFIX/bin/securefront" ;;
esac

"$HOME/bin/securefront" update || true

if ! command -v injscan >/dev/null 2>&1 && [ ! -x "$HOME/bin/injscan" ]; then
  say "Adding injscan (the AI-trick scanner)..."
  curl -fsSL "$INJ" | bash || echo "  (injscan didn't install; Secure Front will offer it again)"
fi

[ -d "$HOME/storage/downloads" ] || echo "Tip: run termux-setup-storage so the check can look in your Download folder."
say "Secure Front $("$HOME/bin/securefront" --version | cut -d' ' -f2) installed."
echo "Open the menu:  securefront"
echo "See a sample flagged phone:  securefront demo"
