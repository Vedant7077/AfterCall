#!/bin/bash
set -eu
cd "$(dirname "$0")/mobile"
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$ANDROID_HOME/platform-tools:$HOME/develop/flutter/bin:$PATH"
adb get-state
flutter pub get
(cd android && ./gradlew assembleDebug)
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb reverse tcp:8000 tcp:8003
adb shell am start -n in.vedant.aftercall/.MainActivity
