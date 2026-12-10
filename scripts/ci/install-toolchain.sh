#!/usr/bin/env bash
# Installs Jawhar's CI toolchain into the Boat snapshot ci-jawhar. The snapshot builder
# (scripts/ci/boat-snapshot.mjs) runs it once per build, from .github/boat-snapshot.json "setup".
# Everything lands under $HOME, which the snapshot keeps; the JDK comes from the "apt" list.
# The env and path entries in .github/boat-snapshot.json point the jobs at these folders.
set -euo pipefail

# Flutter of the last green Quality Gates run on GitHub-hosted runners (29620654902, 2026-07-17):
# subosito/flutter-action resolved "stable" to 3.44.6 that day. Upgrading Flutter is its own change.
FLUTTER_VERSION=3.44.6
FLUTTER_SHA256=a6320fd72e9a2690c08e2a6a70874a30cb120dee7c78f49d2c628bd7c9e20525
# Android command-line tools (sdkmanager); compileSdk 36 and the NDK come from Flutter 3.44.6.
CMDLINE_TOOLS_BUILD=17093898
CMDLINE_TOOLS_SHA1=004febf4fc1c08a429c3a8bb9811ce5b48c69652
ANDROID_PLATFORM=android-36
ANDROID_NDK=28.2.13676358

: "${ANDROID_HOME:?ANDROID_HOME comes from boat-snapshot.json env}"
: "${FIREBASE_EMULATORS_PATH:?FIREBASE_EMULATORS_PATH comes from boat-snapshot.json env}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "== Flutter $FLUTTER_VERSION"
curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" -o "$tmp/flutter.tar.xz"
echo "$FLUTTER_SHA256  $tmp/flutter.tar.xz" | sha256sum -c -
rm -rf "$HOME/flutter"
tar xJf "$tmp/flutter.tar.xz" -C "$HOME"
git config --global --add safe.directory "$HOME/flutter"
flutter config --no-analytics --no-cli-animations >/dev/null
dart --disable-analytics >/dev/null
flutter --version
flutter precache --universal --android

echo "== Android SDK ($ANDROID_PLATFORM, NDK $ANDROID_NDK)"
curl -fsSL "https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS_BUILD}_latest.zip" -o "$tmp/cmdline-tools.zip"
echo "$CMDLINE_TOOLS_SHA1  $tmp/cmdline-tools.zip" | sha1sum -c -
rm -rf "$ANDROID_HOME/cmdline-tools"
mkdir -p "$ANDROID_HOME/cmdline-tools"
unzip -q "$tmp/cmdline-tools.zip" -d "$tmp/sdk"
mv "$tmp/sdk/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
sdkmanager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
yes | "$sdkmanager" --licenses >/dev/null || true
"$sdkmanager" --install "platform-tools" "platforms;$ANDROID_PLATFORM" "ndk;$ANDROID_NDK" >/dev/null
flutter config --android-sdk "$ANDROID_HOME" >/dev/null

# The project asks Gradle for an 8 GB heap (android/gradle.properties), the whole RAM of the `boat`
# machine that builds the release. With -Xmx4g plus a separate Kotlin daemon the release build was
# OOM-killed on 8 GB (2026-12-10: Gradle 5.3 GB + Kotlin daemon 1.7 GB). These settings built the
# release APK with 3.9 GB used at peak. The user-level file wins over the project's.
mkdir -p "$HOME/.gradle"
printf '%s\n' \
  'org.gradle.jvmargs=-Xmx3g -XX:MaxMetaspaceSize=768m -XX:+HeapDumpOnOutOfMemoryError' \
  'org.gradle.workers.max=2' \
  'kotlin.compiler.execution.strategy=in-process' \
  'kotlin.daemon.enabled=false' > "$HOME/.gradle/gradle.properties"

mkdir -p "$FIREBASE_EMULATORS_PATH"
java -version
