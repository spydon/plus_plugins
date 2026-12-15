#!/bin/bash
# Prepares a Linux runner for building the Android example apps.

set -e

source "$(dirname "$0")/retry.sh"

# Gradle retries a dependency download that fails with a transient error
# (HTTP 429/5xx, connection reset, ...) only 3 times within ~3 seconds and then
# disables the repository for the rest of the build. Maven Central and the
# Gradle Plugin Portal rate-limit GitHub-hosted runners for longer than that,
# so retry more often with a longer backoff (2s, 4s, 8s, 16s, 32s).
mkdir -p "$HOME/.gradle"
cat >> "$HOME/.gradle/gradle.properties" <<PROPERTIES
systemProp.org.gradle.internal.repository.max.tentatives=6
systemProp.org.gradle.internal.repository.initial.backoff=2000
PROPERTIES

# Install the NDK and compile SDK the Flutter Gradle plugin uses up front, with
# retries, instead of letting Gradle download them in the middle of the build
# (where a single bad download fails the whole job).
FLUTTER_SDK=${FLUTTER_ROOT:-$(cd "$(dirname "$(command -v flutter)")/.." && pwd -P)}
FLUTTER_EXTENSION="$FLUTTER_SDK/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt"
NDK_VERSION=$(sed -n 's/.*val ndkVersion: String = "\([^"]*\)".*/\1/p' "$FLUTTER_EXTENSION" 2> /dev/null | head -n 1)
COMPILE_SDK=$(sed -n 's/.*val compileSdkVersion: Int = \([0-9]*\).*/\1/p' "$FLUTTER_EXTENSION" 2> /dev/null | head -n 1)

SDK_PACKAGES=()
[ -n "$NDK_VERSION" ] && SDK_PACKAGES+=("ndk;$NDK_VERSION")
[ -n "$COMPILE_SDK" ] && SDK_PACKAGES+=("platforms;android-$COMPILE_SDK")
if [ ${#SDK_PACKAGES[@]} -eq 0 ]; then
  echo "::warning::Could not read the NDK/compile SDK version from $FLUTTER_EXTENSION, skipping SDK pre-installation."
  exit 0
fi

SDKMANAGER="${ANDROID_HOME:-$ANDROID_SDK_ROOT}/cmdline-tools/latest/bin/sdkmanager"
SDKMANAGER_LOG="${RUNNER_TEMP:-/tmp}/sdkmanager.log"

install_sdk_packages() {
  if ! "$SDKMANAGER" --install "$@" > "$SDKMANAGER_LOG" 2>&1; then
    tail -n 30 "$SDKMANAGER_LOG"
    return 1
  fi
}

yes | "$SDKMANAGER" --licenses > /dev/null || true
echo "Installing Android SDK packages: ${SDK_PACKAGES[*]}"
retry 3 600 install_sdk_packages "${SDK_PACKAGES[@]}"
