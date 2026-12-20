#!/usr/bin/env bash
# Install the exact Android NDK requested by the student app before Gradle runs.
# sdkmanager downloads can occasionally be truncated/corrupted on hosted runners;
# retry from a clean SDK cache instead of letting Gradle fail during project setup.
set -Eeuo pipefail

NDK_VERSION="${ANDROID_NDK_VERSION:-28.2.13676358}"
SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"

if [[ -z "$SDK_ROOT" || ! -d "$SDK_ROOT" ]]; then
  echo "Android SDK root is unavailable (ANDROID_SDK_ROOT/ANDROID_HOME)." >&2
  exit 1
fi

SDKMANAGER="$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
if [[ ! -x "$SDKMANAGER" ]]; then
  SDKMANAGER="$(command -v sdkmanager || true)"
fi
if [[ -z "$SDKMANAGER" || ! -x "$SDKMANAGER" ]]; then
  echo "sdkmanager was not found under $SDK_ROOT or on PATH." >&2
  exit 1
fi

NDK_DIR="$SDK_ROOT/ndk/$NDK_VERSION"
EXPECTED_REVISION="Pkg.Revision = $NDK_VERSION"

is_valid_ndk() {
  [[ -f "$NDK_DIR/source.properties" ]] \
    && grep -Fq "$EXPECTED_REVISION" "$NDK_DIR/source.properties" \
    && [[ -x "$NDK_DIR/ndk-build" ]] \
    && [[ -x "$NDK_DIR/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" ]]
}

if is_valid_ndk; then
  echo "Android NDK $NDK_VERSION is already installed and verified."
  exit 0
fi

for attempt in 1 2 3; do
  echo "Installing Android NDK $NDK_VERSION (attempt $attempt/3)..."

  if "$SDKMANAGER" --sdk_root="$SDK_ROOT" --install "ndk;$NDK_VERSION" --verbose; then
    if is_valid_ndk; then
      echo "Android NDK $NDK_VERSION installed and verified."
      exit 0
    fi
    echo "sdkmanager completed, but the NDK installation is incomplete or has the wrong revision." >&2
  else
    echo "sdkmanager failed while installing NDK $NDK_VERSION." >&2
  fi

  # Discard partially extracted packages and cached archives before retrying.
  rm -rf -- "$NDK_DIR"
  if [[ -d "$SDK_ROOT/.temp" ]]; then
    find "$SDK_ROOT/.temp" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
  fi
  if [[ -d "$HOME/.android/cache" ]]; then
    find "$HOME/.android/cache" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
  fi

  if [[ "$attempt" -lt 3 ]]; then
    sleep "$((attempt * 10))"
  fi
done

echo "Could not install a valid Android NDK $NDK_VERSION after 3 clean attempts." >&2
exit 1
