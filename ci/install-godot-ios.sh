#!/usr/bin/env bash
set -euo pipefail
case "$(uname -m)" in
  arm64) arch=arm64;;
  x86_64) arch=x86_64;;
  *) exit 1;;
esac
mkdir -p "$RUNNER_TEMP/godot" "$HOME/Library/Application Support/Godot/export_templates/4.8.stable"
curl --retry 3 -fsSL "https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_macos.$arch.zip" -o "$RUNNER_TEMP/godot.zip"
unzip -q "$RUNNER_TEMP/godot.zip" -d "$RUNNER_TEMP/godot"
bin="$(find "$RUNNER_TEMP/godot" -type f -path '*/Contents/MacOS/Godot' | head -1)"
test -n "$bin"
ln -s "$bin" "$RUNNER_TEMP/godot/godot"
echo "$RUNNER_TEMP/godot" >> "$GITHUB_PATH"
curl --retry 3 -fsSL https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz -o "$RUNNER_TEMP/templates.zip"
unzip -q "$RUNNER_TEMP/templates.zip" 'templates/ios.zip' -d "$RUNNER_TEMP"
cp "$RUNNER_TEMP/templates/ios.zip" "$HOME/Library/Application Support/Godot/export_templates/4.8.stable/"
