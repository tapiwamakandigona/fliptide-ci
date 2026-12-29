#!/usr/bin/env bash
set -euo pipefail
source ci/decrypt.sh
trap 'rm -rf "$SECURE"' EXIT
export XDG_DATA_HOME="$SECURE/test-data"
mkdir -p "$XDG_DATA_HOME/godot"
ln -s "$HOME/Library/Application Support/Godot/export_templates" "$XDG_DATA_HOME/godot/export_templates"
cd "$SECURE/source"
stage "import Godot iOS inputs"
godot --headless --path . --import
python3 - <<'PY'
from pathlib import Path
p=Path("export_presets.cfg")
p.write_text(p.read_text()+"""

[preset.1]
name="iOS"
platform="iOS"
runnable=false
export_filter="all_resources"
include_filter="data/*.json"
exclude_filter="scripts/probe.gd,scripts/probe.gd.uid,tests/*,art_tools/*"
export_path="out/fliptide.xcodeproj"
script_export_mode=2
[preset.1.options]
application/app_store_team_id="AAAAAAAAAA"
application/bundle_identifier="com.tsorostudios.fliptide"
application/short_version="1.0.0"
application/version="12"
application/signature="Fliptide"
application/export_project_only=true
application/targeted_device_family=2
architectures/arm64=true
""")
PY
mkdir -p out
stage "export unsigned Xcode project"
godot --headless --path . --export-release iOS "$PWD/out/fliptide.xcodeproj"
stage "compile unsigned iOS app"
xcodebuild -project out/fliptide.xcodeproj -scheme fliptide -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$SECURE/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
APP="$(find "$SECURE/DerivedData/Build/Products/Release-iphoneos" -maxdepth 1 -name '*.app' -type d | head -1)"
test -n "$APP"
export APP
stage "verify unsigned iOS identity"
python3 - <<'PY'
import json,os,plistlib,subprocess
from pathlib import Path
app=Path(os.environ["APP"])
p=plistlib.loads((app/"Info.plist").read_bytes())
assert p["CFBundleIdentifier"]=="com.tsorostudios.fliptide"
assert p["CFBundleShortVersionString"]=="1.0.0"
assert p["CFBundleVersion"]=="12"
assert not (app/"_CodeSignature").exists()
assert not (app/"embedded.mobileprovision").exists()
binary=app/p["CFBundleExecutable"]
assert "arm64" in subprocess.check_output(["lipo","-archs",str(binary)],text=True)
assert subprocess.run(["codesign","--verify",str(app)],capture_output=True).returncode != 0
report={"package":p["CFBundleIdentifier"],"version":"1.0.0","code":12,
        "source_commit":"170de0000ba8f5a4e0aa915aa65b71cb7dcb0448",
        "unsigned":True,"architecture":"arm64","xcodebuild_succeeded":True,
        "installed_on_device":False}
(Path(os.environ["SECURE"])/"ios-validation.json").write_text(json.dumps(report,indent=2)+"\n")
PY
mkdir -p "$SECURE/ipa/Payload" "$ROOT/deliverables"
cp -R "$APP" "$SECURE/ipa/Payload/"
(cd "$SECURE/ipa" && zip -qry "$ROOT/deliverables/fliptide-1.0.0-12-unsigned.ipa" Payload)
cp "$SECURE/ios-validation.json" "$ROOT/deliverables/"
cd "$ROOT/deliverables"
shasum -a 256 *.ipa > fliptide-ios.sha256
stage "all checks passed"
