#!/usr/bin/env bash
# Installs Jawhar's CI toolchain into Boat snapshots:
# - default (ci-jawhar, .github/boat-snapshot.json): lean Flutter universal + Firestore emulator dir.
# - --android (ci-jawhar-android, .github/boat-snapshot-android.json): also Android SDK/NDK + Gradle cap.
# Everything lands under $HOME, which the snapshot keeps; the JDK comes from the "apt" list.
# The env and path entries in the snapshot config point the jobs at these folders.
set -euo pipefail

install_android=0
for arg in "$@"; do
  case "$arg" in
    --android) install_android=1 ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

# Current stable on 2026-12-22. windows.yml and ios.yml pin the same version. Upgrading Flutter is
# its own change: a minor release can raise the Android, Gradle and package minimums.
FLUTTER_VERSION=3.50.4
FLUTTER_SHA256=42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468
# Android command-line tools (sdkmanager); the NDK version comes from Flutter 3.50.4.
# The app compiles against 37 (android/app/build.gradle.kts), most plugins against 36.
CMDLINE_TOOLS_BUILD=17093898
CMDLINE_TOOLS_SHA1=004febf4fc1c08a429c3a8bb9811ce5b48c69652
ANDROID_PLATFORM=android-37.0
ANDROID_PLUGIN_PLATFORM=android-36
ANDROID_NDK=28.2.13676358

if [ "$install_android" -eq 1 ]; then
  : "${ANDROID_HOME:?ANDROID_HOME comes from boat-snapshot-android.json env}"
else
  : "${FIREBASE_EMULATORS_PATH:?FIREBASE_EMULATORS_PATH comes from boat-snapshot.json env}"
fi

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

if [ "$install_android" -eq 1 ]; then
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
  "$sdkmanager" --install "platform-tools" "platforms;$ANDROID_PLATFORM" "platforms;$ANDROID_PLUGIN_PLATFORM" "ndk;$ANDROID_NDK" >/dev/null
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
else
  flutter precache --universal --no-android
fi

if [ -n "${FIREBASE_EMULATORS_PATH:-}" ]; then
  mkdir -p "$FIREBASE_EMULATORS_PATH"
fi
java -version
