# Android Build

## Prerequisites

- Godot 4.7.2 at `.tools/Godot_v4.7.2-stable_linux.x86_64`
- Godot export templates installed at
  `~/.local/share/godot/export_templates/4.7.2.stable/`
  (`android_debug.apk`, `android_release.apk`, `version.txt`)
- Android SDK at `~/Android/Sdk` with `platform-tools`, `build-tools`, and a
  platform matching the export target
- JDK 17 at `/usr/lib/jvm/java-17-openjdk-amd64`
- Debug keystore at `~/.local/share/godot/keystores/debug.keystore`
  (alias `androiddebugkey`, store/key password `android`)

Godot Editor Settings must contain:

```ini
export/android/android_sdk_path = "/home/rajath/Android/Sdk"
export/android/java_sdk_path = "/usr/lib/jvm/java-17-openjdk-amd64"
export/android/debug_keystore = "/home/rajath/.local/share/godot/keystores/debug.keystore"
export/android/debug_keystore_pass = "android"
```

## Build

```bash
cd "/home/rajath/Desktop/home projects/openworld game"
mkdir -p build
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
  --export-debug "Android" \
  build/Antboy-Simulator-v0.5.0-debug.apk
```

Output: `build/Antboy-Simulator-v0.5.0-debug.apk`

## Verify

```bash
~/Android/Sdk/build-tools/36.0.0/apksigner verify --verbose \
  build/Antboy-Simulator-v0.5.0-debug.apk

~/Android/Sdk/build-tools/36.0.0/aapt2 dump badging \
  build/Antboy-Simulator-v0.5.0-debug.apk | grep -E 'package:|application-label|native-code'
```

## Install on a connected device/emulator

```bash
~/Android/Sdk/platform-tools/adb install -r build/Antboy-Simulator-v0.5.0-debug.apk
~/Android/Sdk/platform-tools/adb shell am start -n com.antboysimulator.game/com.godot.game.GodotApp
```

Package: `com.antboysimulator.game`  
Version: `0.5.0` (code `6`)  
Architectures: `arm64-v8a`, `x86_64`
