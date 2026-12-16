#!/usr/bin/env bash
# Installs the GodotSteam GDExtension into addons/godotsteam/ (git-ignored).
#   tools/install_godotsteam.sh path/to/godotsteam-gdextension.zip
#   tools/install_godotsteam.sh https://.../godotsteam-gdextension.zip
# The archive must contain an addons/godotsteam/ folder (the GodotSteam GDExtension release layout).
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:?usage: install_godotsteam.sh <zip path or URL>}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
if [[ "$SRC" == http* ]]; then
  curl -fsSL -o "$TMP/gs.zip" "$SRC"
  SRC="$TMP/gs.zip"
fi
unzip -q "$SRC" -d "$TMP/x"
FOUND="$(find "$TMP/x" -type d -path '*addons/godotsteam' | head -1)"
if [ -z "$FOUND" ]; then
  echo "No addons/godotsteam folder in archive" >&2
  exit 1
fi
rm -rf addons/godotsteam
cp -r "$FOUND" addons/godotsteam
echo "480" > steam_appid.txt
echo "Installed GodotSteam to addons/godotsteam ($(ls addons/godotsteam | tr '\n' ' '))"
