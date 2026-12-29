#!/usr/bin/env bash
set -euo pipefail
source ci/decrypt.sh
trap 'rm -rf "$SECURE"' EXIT
export EXPECTED_CODE="$(python3 -c 'import json; print(json.load(open("build.json"))["version_code"])')"
VERSION="$(python3 -c 'import json; print(json.load(open("build.json"))["version"])')"
SLUG="fliptide-$VERSION-$EXPECTED_CODE"
export XDG_DATA_HOME="$SECURE/test-data"
mkdir -p "$XDG_DATA_HOME/godot"
ln -s "$HOME/.local/share/godot/export_templates" "$XDG_DATA_HOME/godot/export_templates"
cd "$SECURE/source"
stage "Godot import"
godot --headless --path . --import
stage "rules and native billing adapter tests"
timeout 240 godot --headless --path . tests/rules.tscn -- --check
timeout 120 godot --headless --path . tests/billing.tscn
stage "Compatibility self-tests at 960x432 and 1280x720"
for size in 960x432 1280x720; do
  timeout 600 xvfb-run -a godot --path . --rendering-method gl_compatibility \
    --resolution "$size" --audio-driver Dummy -- --selftest > "$SECURE/selftest-$size.log" 2>&1
  ! grep -q '^SCRIPT ERROR:' "$SECURE/selftest-$size.log"
  grep -q '^SELFTEST' "$SECURE/selftest-$size.log"
done
stage "export Android App Bundle"
mkdir -p android/build out
unzip -q "$HOME/.local/share/godot/export_templates/4.8.stable/android_source.zip" -d android/build
godot --version > android/.build_version
chmod +x android/build/gradlew
# Export unsigned first; jarsigner below supports distinct store and key passwords.
python3 - <<'PY'
from pathlib import Path
p=Path("export_presets.cfg")
s=p.read_text()
assert s.count("package/signed=true") == 1
p.write_text(s.replace("package/signed=true", "package/signed=false"))
PY
godot --headless --path . --export-release Android "$PWD/out/export.aab"
python3 - <<'PY'
import zipfile,re
with zipfile.ZipFile("out/export.aab") as src, zipfile.ZipFile("out/unsigned.aab","w") as dst:
    for item in src.infolist():
        if not re.fullmatch(r"META-INF/(MANIFEST\.MF|[^/]+\.(SF|RSA|DSA|EC))",item.filename,re.I):
            dst.writestr(item,src.read(item))
PY
stage "sign and validate final AAB"
jarsigner -keystore "$SECURE/upload.keystore" -storepass:file "$SECURE/store-pass" \
  -keypass:file "$SECURE/key-pass" -digestalg SHA-256 -sigalg SHA256withRSA \
  -signedjar "out/$SLUG.aab" out/unsigned.aab "$KEY_ALIAS"
export BUNDLETOOL="$RUNNER_TEMP/bundletool.jar"
python3 tools/release_validate.py "out/$SLUG.aab"
stage "build universal APK and verify upload certificate"
java -jar "$BUNDLETOOL" build-apks --bundle="out/$SLUG.aab" --output="$SECURE/game.apks" \
  --mode=universal --ks="$SECURE/upload.keystore" --ks-pass=file:"$SECURE/store-pass" \
  --key-pass=file:"$SECURE/key-pass" --ks-key-alias="$KEY_ALIAS"
unzip -p "$SECURE/game.apks" universal.apk > "out/$SLUG.apk"
APKSIGNER="$ANDROID_HOME/build-tools/36.1.0/apksigner"
"$APKSIGNER" verify --verbose --print-certs "out/$SLUG.apk" > "$SECURE/apk-cert.txt"
python3 - <<'PY'
import os,re,json
from pathlib import Path
text=(Path(os.environ["SECURE"])/"apk-cert.txt").read_text()
found=re.findall(r"Signer #\d+ certificate SHA-256 digest: ([0-9a-fA-F]+)",text)
assert found == [os.environ["EXPECTED_CERT_SHA256"]], "APK upload certificate mismatch"
report_path=next(Path("out").glob("*.validation.json"))
report=json.loads(report_path.read_text())
report["apk_upload_sha256"]=found[0]
report["apk_signature_verified"]=True
report_path.write_text(json.dumps(report,indent=2)+"\n")
PY
stage "publish allowlisted signed deliverables"
mkdir -p "$ROOT/deliverables"
cp "out/$SLUG.apk" "out/$SLUG.aab" "out/$SLUG.validation.json" "$ROOT/deliverables/"
cd "$ROOT/deliverables"
sha256sum "$SLUG.apk" "$SLUG.aab" > "$SLUG.sha256"
stage "check Billing permission"
grep -q 'com.android.vending.BILLING' "$SECURE/source/out/$SLUG.manifest.xml"
stage "all checks passed"
