#!/usr/bin/env bash
# Snapshot only (boat-snapshot.json "warm"): one release APK build fills ~/.gradle with the Gradle
# distribution, plugins and dependencies, and lets AGP fetch the build-tools it wants, so the
# Android release job starts warm. android/app/build.gradle.kts refuses to configure without
# release signing, so this signs with a throwaway keystore that dies with the pruned build source.
set -euo pipefail
keystore=android/app/upload-keystore.jks
test ! -e "$keystore" || { echo "refusing to overwrite $keystore" >&2; exit 1; }
keytool -genkeypair -keystore "$keystore" -storepass snapshot-warm -keypass snapshot-warm \
  -alias warm -keyalg RSA -keysize 2048 -validity 1 -dname "CN=snapshot warm" >/dev/null
export ANDROID_KEYSTORE_PASSWORD=snapshot-warm ANDROID_KEY_ALIAS=warm ANDROID_KEY_PASSWORD=snapshot-warm
flutter build apk --release
(cd android && ./gradlew --stop)
rm -f "$keystore"
