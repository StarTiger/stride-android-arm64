#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUNDLE_DIR="${1:-${SCRIPT_DIR}}"
DOTNET_ROOT="${DOTNET_ROOT:-${HOME}/.dotnet}"
ANDROID_HOME="${ANDROID_HOME:-${HOME}/android-sdk}"

SDK_PACKS_BASE="${DOTNET_ROOT}/packs/Microsoft.Android.Sdk.Linux"
if [ ! -d "${SDK_PACKS_BASE}" ]; then
  echo "ERROR: Microsoft.Android.Sdk.Linux pack directory not found at ${SDK_PACKS_BASE}" >&2
  exit 1
fi

LATEST_PACK_VER="$(find "${SDK_PACKS_BASE}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n 1)"
if [ -z "${LATEST_PACK_VER}" ]; then
  echo "ERROR: No versioned Microsoft.Android.Sdk.Linux pack found under ${SDK_PACKS_BASE}" >&2
  exit 1
fi

PACK_DIR="${SDK_PACKS_BASE}/${LATEST_PACK_VER}"
echo "==> Patching Microsoft.Android.Sdk.Linux pack: ${PACK_DIR}"

# 1. Extract ARM64 Android SDK
SDK_ARCHIVE="${BUNDLE_DIR}/sdk/android-sdk-linux-arm64.tar.gz"
if [ ! -f "${SDK_ARCHIVE}" ]; then
  echo "ERROR: Missing SDK archive at ${SDK_ARCHIVE}" >&2
  exit 1
fi

echo "==> Extracting ARM64 Android SDK to ${ANDROID_HOME}..."
mkdir -p "${ANDROID_HOME}"
tar -xzf "${SDK_ARCHIVE}" -C "${ANDROID_HOME}"

# 2. Replace tools/Linux/aapt2 with ARM64 aapt2
ARM64_AAPT2="$(find "${ANDROID_HOME}" -type f -name aapt2 | sort -V | tail -n 1)"
if [ -z "${ARM64_AAPT2}" ] || [ ! -f "${ARM64_AAPT2}" ]; then
  echo "ERROR: Could not locate ARM64 aapt2 inside ${ANDROID_HOME}" >&2
  exit 1
fi

echo "==> Replacing tools/Linux/aapt2 with ${ARM64_AAPT2}..."
mkdir -p "${PACK_DIR}/tools/Linux"
cp -f "${ARM64_AAPT2}" "${PACK_DIR}/tools/Linux/aapt2"
chmod +x "${PACK_DIR}/tools/Linux/aapt2"

# 3. Replace tools/libMono.Unix.so, tools/libzip.so*, and tools/libZipSharpNative-3-3.so
GLUE_DIR="${BUNDLE_DIR}/glue"
if [ ! -d "${GLUE_DIR}" ]; then
  echo "ERROR: Missing glue directory at ${GLUE_DIR}" >&2
  exit 1
fi

echo "==> Replacing native glue libraries in ${PACK_DIR}/tools/..."
rm -f "${PACK_DIR}/tools/libMono.Unix.so" \
      "${PACK_DIR}/tools/libZipSharpNative-3-3.so" \
      "${PACK_DIR}/tools/libzip.so"*

cp -a "${GLUE_DIR}/libMono.Unix.so" "${PACK_DIR}/tools/"
cp -a "${GLUE_DIR}/libzip.so"* "${PACK_DIR}/tools/"
cp -a "${GLUE_DIR}/libZipSharpNative-3-3.so" "${PACK_DIR}/tools/"

# 4. Replace tools/Linux/binutils/bin/ with bundled ARM64 LLVM binutils
if [ ! -d "${GLUE_DIR}/binutils/bin" ]; then
  echo "ERROR: Missing ARM64 LLVM binutils at ${GLUE_DIR}/binutils/bin" >&2
  exit 1
fi

echo "==> Replacing ${PACK_DIR}/tools/Linux/binutils/bin/ with ARM64 LLVM binutils..."
rm -rf "${PACK_DIR}/tools/Linux/binutils/bin"
mkdir -p "${PACK_DIR}/tools/Linux/binutils/bin"
cp -a "${GLUE_DIR}/binutils/bin/." "${PACK_DIR}/tools/Linux/binutils/bin/"
chmod +x "${PACK_DIR}/tools/Linux/binutils/bin/as"

echo "==> Successfully patched .NET Android SDK for ARM64!"
