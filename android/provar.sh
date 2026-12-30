#!/bin/zsh
# Provas do Android num emulador já ligado. Uso: ./provar.sh
set -e
cd "${0:A:h}"
export ANDROID_HOME=${PWD:h}/.ferramentas/android-sdk; adb=$ANDROID_HOME/platform-tools/adb
python3 -I -m http.server 18080 --bind 127.0.0.1 --directory ../ensaio >/dev/null 2>&1 &
servidor=$!; trap "kill $servidor" EXIT
./gradlew --console=plain -q :app:assembleDebug :app:assembleDebugAndroidTest
$adb -e install -r -t app/build/outputs/apk/debug/app-debug.apk >/dev/null
$adb -e install -r -t app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk >/dev/null
$adb -e shell am instrument -w ai.letsjoin.centralmuse.ensaio.test/androidx.test.runner.AndroidJUnitRunner | tee ../.ferramentas/provas-android.txt
grep -q "^OK (" ../.ferramentas/provas-android.txt
