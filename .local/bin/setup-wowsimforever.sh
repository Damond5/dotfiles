#!/usr/bin/env bash
# WoW Forever sim: local WoWSims Forever build (~/Applications, like AppImages).
# Idempotent - safe to re-run. Downloads the binary only if missing (or --force);
# the binary itself self-updates in-place on each launch (no -nvc), so this
# script is bootstrap/repair only. Called from ~/install.sh (gaming), or standalone.
# Pass --force (or -f) to re-download the binary regardless.
set -euo pipefail

FORCE=false
if [[ "${1:-}" == "--force" || "${1:-}" == "-f" ]]; then
  FORCE=true
fi

case "$(uname -m)" in
  x86_64)  ARCH=amd64 ;;
  aarch64) ARCH=arm64 ;;
  *) echo "wowsimforever: unsupported arch $(uname -m)" >&2; exit 1 ;;
esac

BIN_DIR="$HOME/Applications/wowsimforever"
BIN="$BIN_DIR/wowsimforever"
mkdir -p "$BIN_DIR" ~/.local/share/applications ~/.local/share/icons/hicolor/512x512/apps

TMP=
cleanup_tmp() { if [[ -n $TMP ]]; then rm -rf "$TMP"; fi; }
trap cleanup_tmp EXIT

if [[ $FORCE == true || ! -x $BIN ]]; then
  TMP=$(mktemp -d)
  curl -fLo "$TMP/wowsimforever.zip" \
    "https://github.com/wowsims/forever/releases/latest/download/wowsimforever_linux_${ARCH}.zip"
  unzip -o "$TMP/wowsimforever.zip" -d "$BIN_DIR"
  chmod +x "$BIN"
else
  echo "wowsimforever present, skipping download (self-updates on launch; --force to re-download)"
fi

curl -fsLo ~/.local/share/icons/hicolor/512x512/apps/wowsimforever.png \
  https://raw.githubusercontent.com/wowsims/forever/master/assets/img/WoW-Simulator-Icon.png || true
gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor 2>/dev/null || true

cat > ~/.local/share/applications/wowsimforever.desktop <<EOF
[Desktop Entry]
Type=Application
Name=WoW Forever Sim
GenericName=WoW Simulator
Comment=WoWSims Forever (local, auto-updates on launch)
Exec=$BIN
Icon=wowsimforever
Terminal=false
Categories=Game;
StartupNotify=false
EOF
update-desktop-database ~/.local/share/applications 2>/dev/null || true
echo "WoW Forever Sim installed: $BIN (search launcher for 'WoW Forever Sim')"
