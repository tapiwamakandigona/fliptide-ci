#!/usr/bin/env bash
set -euo pipefail
mkdir -p evidence
old="$(find old -name '*.apk' | head -1)"
new="$(find new -name '*.apk' | head -1)"
test -n "$old"; test -n "$new"
export OLD_APK="$old" NEW_APK="$new"
APKSIGNER="$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)"
AAPT="$(find "$ANDROID_HOME/build-tools" -name aapt | sort -V | tail -1)"
"$AAPT" dump badging "$old" > evidence/old-apk-badging.txt
"$AAPT" dump badging "$new" > evidence/new-apk-badging.txt
"$APKSIGNER" verify --print-certs "$old" > evidence/old-certificate.txt
"$APKSIGNER" verify --print-certs "$new" > evidence/new-certificate.txt
python3 - <<'PY'
from pathlib import Path
import re
for stem,code,version in [("old",11,"0.5.2"),("new",12,"1.0.0")]:
    s=Path(f"evidence/{stem}-apk-badging.txt").read_text()
    assert f"name='com.tsorostudios.fliptide' versionCode='{code}' versionName='{version}'" in s
    cert=Path(f"evidence/{stem}-certificate.txt").read_text()
    assert "39cdb292e19291fa044c8bd39396369dfa7cc43cbef07ee7fd3f15880b833a43" in cert
PY
adb install "$old" | tee evidence/old-install.txt
adb shell monkey -p com.tsorostudios.fliptide -c android.intent.category.LAUNCHER 1
sleep 15
adb shell pidof com.tsorostudios.fliptide > evidence/old-pid.txt
adb exec-out screencap -p > evidence/before-flutter-0.5.2.png
adb shell am force-stop com.tsorostudios.fliptide
adb logcat -c
adb install -r "$new" | tee evidence/upgrade-install.txt
grep -q Success evidence/upgrade-install.txt
adb shell dumpsys package com.tsorostudios.fliptide > evidence/package-after.txt
adb shell monkey -p com.tsorostudios.fliptide -c android.intent.category.LAUNCHER 1
sleep 20
adb shell pidof com.tsorostudios.fliptide > evidence/new-pid.txt
adb shell dumpsys activity activities > evidence/activity-after.txt
adb exec-out screencap -p > evidence/after-godot-1.0.0.png
adb logcat -d > evidence/logcat.txt
python3 - <<'PY'
from pathlib import Path
import hashlib,json,os,re
p=Path("evidence")
log=(p/"logcat.txt").read_text()
assert not re.search(r"FATAL EXCEPTION|Fatal signal \d+|SCRIPT ERROR:|Parse Error:",log), "Crash or script error in logcat"
assert "versionCode=12 " in (p/"package-after.txt").read_text()
assert "com.tsorostudios.fliptide" in (p/"activity-after.txt").read_text()
assert (p/"new-pid.txt").read_text().strip()
report={
  "source_commit":"170de0000ba8f5a4e0aa915aa65b71cb7dcb0448",
  "old_version":"0.5.2","old_code":11,"new_version":"1.0.0","new_code":12,
  "package":"com.tsorostudios.fliptide",
  "old_apk_sha256":hashlib.sha256(Path(os.environ["OLD_APK"]).read_bytes()).hexdigest(),
  "new_apk_sha256":hashlib.sha256(Path(os.environ["NEW_APK"]).read_bytes()).hexdigest(),
  "old_apk_run":51221647489,"new_apk_run":52508459274,
  "adb_install_r_success":True,"process_alive_after_20_seconds":True,
  "no_fatal_or_script_error_in_logcat":True,
  "emulator_api":35,"emulator_arch":"x86_64",
  "physical_phone_tested":False,
  "live_play_installed_apk_tested":False,
  "limitation":"Upgrade tested over upload-key-signed Flutter 0.5.2 (11) from its CI artifact, not a Play-installed binary. Play app-signing key comparison and Play-delivered upgrade remain separate."
}
(p/"startup-upgrade.json").write_text(json.dumps(report,indent=2)+"\n")
PY
