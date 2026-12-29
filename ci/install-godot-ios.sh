#!/usr/bin/env bash
set -euo pipefail
XCODE="$(python3 - <<'PY'
import glob,plistlib,re
from pathlib import Path
choices=[]
for p in glob.glob("/Applications/Xcode*.app"):
    try:
        v=plistlib.loads((Path(p)/"Contents/Info.plist").read_bytes())["CFBundleShortVersionString"]
        n=tuple(int(x) for x in re.findall(r"\d+",v))
        if n and n[0]>=26: choices.append((n,p))
    except (OSError,KeyError,ValueError): pass
assert choices, "Godot 4.8 requires an installed Xcode 26+ SDK for this iOS build."
print(max(choices)[1])
PY
)"
sudo xcode-select --switch "$XCODE/Contents/Developer"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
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
