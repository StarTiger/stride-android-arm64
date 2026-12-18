#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="${1:-./dist/glue}"
mkdir -p "${OUT_DIR}/binutils/bin"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

echo "==> Building ARM64 glue libraries into ${OUT_DIR}"

# 1. Build libzip shared library from dotnet/android-libzipsharp
echo "==> Cloning dotnet/android-libzipsharp..."
git clone --depth 1 --recursive https://github.com/dotnet/android-libzipsharp.git "${WORK_DIR}/android-libzipsharp"

echo "==> Building external/libzip with CMake + Ninja..."
cmake -S "${WORK_DIR}/android-libzipsharp/external/libzip" \
      -B "${WORK_DIR}/build-libzip" \
      -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_SHARED_LIBS=ON \
      -DBUILD_TOOLS=OFF \
      -DBUILD_REGRESS=OFF \
      -DBUILD_EXAMPLES=OFF \
      -DBUILD_DOC=OFF \
      -DENABLE_COMMONCRYPTO=OFF \
      -DENABLE_GNUTLS=OFF \
      -DENABLE_MBEDTLS=OFF \
      -DENABLE_OPENSSL=ON

cmake --build "${WORK_DIR}/build-libzip" --parallel "$(nproc)"

echo "==> Copying libzip.so* and creating libZipSharpNative-3-3.so symlink..."
cp -a "${WORK_DIR}/build-libzip/lib/libzip.so"* "${OUT_DIR}/"
if [ ! -e "${OUT_DIR}/libzip.so" ]; then
  LIBZIP_TARGET="$(basename "$(find "${OUT_DIR}" -maxdepth 1 -name 'libzip.so*' -type f | head -n 1)")"
  ln -sf "${LIBZIP_TARGET}" "${OUT_DIR}/libzip.so"
fi
ln -sf libzip.so "${OUT_DIR}/libZipSharpNative-3-3.so"

# 2. Compile ARM64 libMono.Unix.so shim
echo "==> Compiling libMono.Unix.so ARM64 shim..."
cat <<'EOF' > "${WORK_DIR}/mono_unix_shim.c"
#include <errno.h>
#include <stdint.h>
#include <sys/stat.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))

EXPORT int32_t Mono_Posix_Syscall_chmod(const char *path, uint32_t mode) {
    return (int32_t)chmod(path, (mode_t)mode);
}

EXPORT int32_t Mono_Posix_Syscall_symlink(const char *oldpath, const char *newpath) {
    return (int32_t)symlink(oldpath, newpath);
}

EXPORT int64_t Mono_Posix_Syscall_readlink(const char *path, char *buf, uint64_t bufsiz) {
    return (int64_t)readlink(path, buf, (size_t)bufsiz);
}

EXPORT int32_t Mono_Posix_Stdlib_GetLastError(void) {
    return (int32_t)errno;
}
EOF

clang -shared -fPIC -O2 -o "${OUT_DIR}/libMono.Unix.so" "${WORK_DIR}/mono_unix_shim.c"

# 3. Bundle ARM64 LLVM binutils
echo "==> Bundling ARM64 LLVM binutils..."
LLVM_TOOLS=(lld ld.lld llc llvm-mc llvm-objcopy llvm-strip)

for tool in "${LLVM_TOOLS[@]}"; do
  tool_path="$(command -v "${tool}" || true)"
  if [ -z "${tool_path}" ]; then
    echo "ERROR: Required LLVM tool '${tool}' not found in PATH." >&2
    exit 1
  fi
  cp -L "${tool_path}" "${OUT_DIR}/binutils/bin/${tool}"
  chmod +x "${OUT_DIR}/binutils/bin/${tool}"
done

ln -sf ld.lld "${OUT_DIR}/binutils/bin/ld"

cat <<'EOF' > "${OUT_DIR}/binutils/bin/as"
#!/bin/sh
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
exec "${SCRIPT_DIR}/llvm-mc" -assemble "$@"
EOF
chmod +x "${OUT_DIR}/binutils/bin/as"

echo "==> ARM64 glue build complete:"
ls -la "${OUT_DIR}" "${OUT_DIR}/binutils/bin"
