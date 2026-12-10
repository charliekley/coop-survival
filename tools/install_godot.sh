#!/usr/bin/env bash
# Installs the pinned Godot (from .godot-version) for Linux CI/containers.
#   tools/install_godot.sh              -> editor binary as `godot` in $GODOT_BIN_DIR (default ~/.local/bin)
#   tools/install_godot.sh --templates  -> also export templates
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(tr -d '[:space:]' < .godot-version)"          # e.g. 4.7.2-stable
TPL_DIR_NAME="${VERSION/-/.}"                            # e.g. 4.7.2.stable
INSTALL_DIR="${GODOT_INSTALL_DIR:-$HOME/.local/godot/$VERSION}"
BIN_DIR="${GODOT_BIN_DIR:-$HOME/.local/bin}"
BASE="https://github.com/godotengine/godot/releases/download/$VERSION"
mkdir -p "$INSTALL_DIR" "$BIN_DIR"
BIN="$INSTALL_DIR/Godot_v${VERSION}_linux.x86_64"
if [ ! -x "$BIN" ]; then
  echo "Downloading Godot $VERSION..."
  curl -fsSL -o "$INSTALL_DIR/godot.zip" "$BASE/Godot_v${VERSION}_linux.x86_64.zip"
  unzip -o -q "$INSTALL_DIR/godot.zip" -d "$INSTALL_DIR" && rm "$INSTALL_DIR/godot.zip"
fi
ln -sf "$BIN" "$BIN_DIR/godot"
if [ "${1:-}" = "--templates" ]; then
  TPL="$HOME/.local/share/godot/export_templates/$TPL_DIR_NAME"
  if [ ! -f "$TPL/windows_release_x86_64.exe" ]; then
    echo "Downloading export templates..."
    curl -fsSL -o "$INSTALL_DIR/tpl.tpz" "$BASE/Godot_v${VERSION}_export_templates.tpz"
    mkdir -p "$TPL" && unzip -o -q "$INSTALL_DIR/tpl.tpz" -d "$INSTALL_DIR/tpl"
    mv "$INSTALL_DIR"/tpl/templates/* "$TPL/" && rm -rf "$INSTALL_DIR/tpl" "$INSTALL_DIR/tpl.tpz"
  fi
fi
"$BIN_DIR/godot" --version --headless
