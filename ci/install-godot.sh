#!/usr/bin/env bash
set -euo pipefail
sdkmanager="$(find "$ANDROID_HOME/cmdline-tools" -name sdkmanager -type f | sort -V | tail -1)"
test -n "$sdkmanager"
"$sdkmanager" --sdk_root="$ANDROID_HOME" 'platforms;android-36' 'build-tools;36.1.0'
mkdir -p "$RUNNER_TEMP/godot" "$HOME/.local/share/godot/export_templates/4.8.stable" "$HOME/.config/godot"
curl --retry 3 -fsSL https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip -o "$RUNNER_TEMP/godot.zip"
unzip -q "$RUNNER_TEMP/godot.zip" -d "$RUNNER_TEMP/godot"
ln -s "$RUNNER_TEMP/godot/Godot_v4.8-stable_linux.x86_64" "$RUNNER_TEMP/godot/godot"
echo "$RUNNER_TEMP/godot" >> "$GITHUB_PATH"
curl --retry 3 -fsSL https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz -o "$RUNNER_TEMP/templates.zip"
unzip -q "$RUNNER_TEMP/templates.zip" 'templates/android*' -d "$RUNNER_TEMP"
cp "$RUNNER_TEMP"/templates/android* "$HOME/.local/share/godot/export_templates/4.8.stable/"
printf '[gd_resource type="EditorSettings" format=3]\n\n[resource]\nexport/android/android_sdk_path = "%s"\nexport/android/java_sdk_path = "%s"\n' \
  "$ANDROID_HOME" "$JAVA_HOME" > "$HOME/.config/godot/editor_settings-4.8.tres"
curl --retry 3 -fsSL https://github.com/google/bundletool/releases/download/1.18.3/bundletool-all-1.18.3.jar -o "$RUNNER_TEMP/bundletool.jar"
