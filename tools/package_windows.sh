#!/usr/bin/env bash
# Builds the Windows release and packs it into build/windows/backdraft-protocol-<version>-windows.zip:
# the game, the DLL it needs and the key binding sheets (German and English).
# Set GODOT to the Godot 4.8 executable; its export templates must be installed.
set -euo pipefail
GODOT="${GODOT:-/mnt/e/Godot/Godot_v4.8-stable_win64_console.exe}"
cd "$(dirname "$0")/.."
PROJ="$(wslpath -w "$PWD" 2>/dev/null || pwd)"
OUT="build/windows"
FOLDER="Backdraft Protocol"
VERSION="$(sed -n 's/^application\/product_version="\([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p' export_presets.cfg)"
[ -n "$VERSION" ] || { echo "No product_version in export_presets.cfg" >&2; exit 1; }
ZIP="$PWD/$OUT/backdraft-protocol-$VERSION-windows.zip"

mkdir -p "$OUT"

# Godot loads the add-on from a temporary copy (~win_locale_fix.dll). An open editor locks that
# copy, and the export would print errors because it cannot overwrite it. Windows allows a loaded
# DLL to be renamed, so move it out of the way. Leftovers go once no editor uses them.
rm -f .godot/locked_win_locale_fix.*.dll 2>/dev/null || true
TEMP_DLL="addons/win_locale_fix/~win_locale_fix.dll"
if [ -e "$TEMP_DLL" ]; then
  mv "$TEMP_DLL" ".godot/locked_win_locale_fix.$$.dll"
fi

"$GODOT" --headless --audio-driver Dummy --path "$PROJ" --export-release "Windows Desktop"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/$FOLDER"
cp "$OUT/backdraft-protocol.exe" "$OUT/win_locale_fix.dll" docs/keys_de.pdf docs/keys_en.pdf "$STAGE/$FOLDER/"
(cd "$STAGE" && zip -qr release.zip "$FOLDER")
mv -f "$STAGE/release.zip" "$ZIP"
unzip -l "$ZIP"
