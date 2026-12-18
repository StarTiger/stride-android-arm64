#!/system/bin/sh
set -eu

REPO="${REPO:-StarTiger/stride-android-arm64}"
CHROOT_DIR="${CHROOT_DIR:-/data/local/stride-linux}"
ROOTFS_URL="${ROOTFS_URL:-https://raw.githubusercontent.com/debuerreotype/docker-debian-artifacts/dist-arm64v8/bookworm/slim/oci/blobs/rootfs.tar.gz}"
BUNDLE_URL="https://github.com/${REPO}/releases/latest/download/stride-android-arm64-bundle.tar.gz"
LAUNCHER_PATH="/data/local/tmp/stride-env"

# Verify ARM64 architecture
ARCH="$(uname -m)"
if [ "${ARCH}" != "aarch64" ]; then
  echo "ERROR: Unsupported architecture '${ARCH}'. This installer requires aarch64 (ARM64)." >&2
  exit 1
fi

is_mounted() {
  grep -qs " $1 " /proc/mounts
}

cleanup_stride_44() {
  TARGET_HOME="$1"
  DOTNET_BIN="$2"
  echo "==> Checking for existing Stride 4.4 artifacts to remove before installing 4.3.0..."

  # Remove cached Stride 4.4 NuGet packages if present
  if [ -d "${TARGET_HOME}/.nuget/packages" ]; then
    find "${TARGET_HOME}/.nuget/packages" -maxdepth 2 -type d -iname '4.4*' -path '*[Ss]tride*' -exec rm -rf {} + 2>/dev/null || true
  fi

  # Remove any Stride 4.4 templates if present
  if [ -d "${TARGET_HOME}/.templateengine" ]; then
    find "${TARGET_HOME}/.templateengine" -iname '*stride*4.4*' -exec rm -rf {} + 2>/dev/null || true
  fi
  if [ -x "${DOTNET_BIN}" ]; then
    if "${DOTNET_BIN}" new list 2>/dev/null | grep -qi "stride.*4\.4"; then
      "${DOTNET_BIN}" new uninstall Stride.Templates >/dev/null 2>&1 || true
    fi
  fi
}

install_linux_direct() {
  TARGET_HOME="${HOME:-/root}"
  DOTNET_ROOT="${TARGET_HOME}/.dotnet"
  ANDROID_HOME="${TARGET_HOME}/android-sdk"
  WORK_TMP="$(mktemp -d)"

  cleanup_stride_44 "${TARGET_HOME}" "${DOTNET_ROOT}/dotnet"

  echo "==> Installing .NET 10 (ARM64) into ${DOTNET_ROOT}..."
  curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel 10.0 --architecture arm64 --install-dir "${DOTNET_ROOT}"

  export DOTNET_ROOT
  export ANDROID_HOME
  export PATH="${DOTNET_ROOT}:${DOTNET_ROOT}/tools:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${PATH}"

  echo "==> Installing .NET Android workload..."
  "${DOTNET_ROOT}/dotnet" workload install android

  echo "==> Downloading stride-android-arm64-bundle.tar.gz from ${BUNDLE_URL}..."
  curl -fsSL -o "${WORK_TMP}/stride-android-arm64-bundle.tar.gz" "${BUNDLE_URL}"
  mkdir -p "${WORK_TMP}/bundle"
  tar -xzf "${WORK_TMP}/stride-android-arm64-bundle.tar.gz" -C "${WORK_TMP}/bundle"

  echo "==> Patching .NET Android SDK for ARM64..."
  chmod +x "${WORK_TMP}/bundle/patch-dotnet-android.sh"
  bash "${WORK_TMP}/bundle/patch-dotnet-android.sh" "${WORK_TMP}/bundle"

  rm -rf "${WORK_TMP}"

  BASHRC="${TARGET_HOME}/.bashrc"
  touch "${BASHRC}"
  if ! grep -qs "# stride-android-arm64 environment" "${BASHRC}"; then
    cat <<'EOF' >> "${BASHRC}"

# stride-android-arm64 environment
export DOTNET_ROOT="$HOME/.dotnet"
export ANDROID_HOME="$HOME/android-sdk"
export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"
EOF
  fi

  echo "==> Stride 4.3.0 + .NET 10 Android ARM64 installation complete!"
  echo "    Run: source ${BASHRC}"
}

install_android_chroot() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: Root privileges are required on Android. Run with: su -c \"curl -fsSL https://raw.githubusercontent.com/${REPO}/main/install.sh | sh\"" >&2
    exit 1
  fi

  echo "==> Detected rooted Android ARM64 environment."
  echo "==> Cleaning up any previous Stride 4.4 launcher/temp files if present..."
  rm -f "${LAUNCHER_PATH}" /data/local/tmp/debian-bookworm-slim-arm64v8.tar.*

  echo "==> Setting up Debian 12 Bookworm slim (arm64v8) chroot in ${CHROOT_DIR}..."
  mkdir -p "${CHROOT_DIR}"

  if [ ! -x "${CHROOT_DIR}/bin/bash" ]; then
    ROOTFS_TAR="/data/local/tmp/debian-bookworm-slim-arm64v8.tar.gz"
    echo "==> Downloading Debian 12 Bookworm slim arm64v8 rootfs..."
    curl -fsSL -o "${ROOTFS_TAR}" "${ROOTFS_URL}"
    echo "==> Extracting rootfs into ${CHROOT_DIR}..."
    tar -xzf "${ROOTFS_TAR}" -C "${CHROOT_DIR}"
    rm -f "${ROOTFS_TAR}"
  else
    echo "==> Existing Debian rootfs found at ${CHROOT_DIR}, reusing."
  fi

  echo "==> Configuring DNS (/etc/resolv.conf)..."
  mkdir -p "${CHROOT_DIR}/etc"
  cat <<'EOF' > "${CHROOT_DIR}/etc/resolv.conf"
nameserver 8.8.8.8
nameserver 1.1.1.1
EOF

  echo "==> Mounting virtual filesystems (/proc, /sys, /dev, /dev/pts)..."
  mkdir -p "${CHROOT_DIR}/proc" "${CHROOT_DIR}/sys" "${CHROOT_DIR}/dev" "${CHROOT_DIR}/dev/pts"
  is_mounted "${CHROOT_DIR}/proc"    || mount -t proc proc "${CHROOT_DIR}/proc"
  is_mounted "${CHROOT_DIR}/sys"     || mount -t sysfs sysfs "${CHROOT_DIR}/sys"
  is_mounted "${CHROOT_DIR}/dev"     || mount -o bind /dev "${CHROOT_DIR}/dev"
  is_mounted "${CHROOT_DIR}/dev/pts" || mount -o bind /dev/pts "${CHROOT_DIR}/dev/pts"

  echo "==> Bootstrapping packages, .NET 10, Android workload, and ARM64 patches inside chroot..."
  chroot "${CHROOT_DIR}" /usr/bin/env -i \
    HOME=/root \
    TERM="${TERM:-xterm-256color}" \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    REPO="${REPO}" \
    BUNDLE_URL="${BUNDLE_URL}" \
    /bin/bash -euo pipefail -c '
      export DEBIAN_FRONTEND=noninteractive
      apt-get update
      apt-get install -y --no-install-recommends curl ca-certificates libicu72 zlib1g

      export DOTNET_ROOT="/root/.dotnet"
      export ANDROID_HOME="/root/android-sdk"

      echo "==> Checking for existing Stride 4.4 packages/templates inside chroot..."
      if [ -d "/root/.nuget/packages" ]; then
        find "/root/.nuget/packages" -maxdepth 2 -type d -iname "4.4*" -path "*[Ss]tride*" -exec rm -rf {} + 2>/dev/null || true
      fi
      if [ -d "/root/.templateengine" ]; then
        find "/root/.templateengine" -iname "*stride*4.4*" -exec rm -rf {} + 2>/dev/null || true
      fi
      if [ -x "$DOTNET_ROOT/dotnet" ]; then
        if "$DOTNET_ROOT/dotnet" new list 2>/dev/null | grep -qi "stride.*4\.4"; then
          "$DOTNET_ROOT/dotnet" new uninstall Stride.Templates >/dev/null 2>&1 || true
        fi
      fi

      curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel 10.0 --architecture arm64 --install-dir "$DOTNET_ROOT"

      export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"

      dotnet workload install android

      WORK_TMP="$(mktemp -d)"
      curl -fsSL -o "${WORK_TMP}/stride-android-arm64-bundle.tar.gz" "${BUNDLE_URL}"
      mkdir -p "${WORK_TMP}/bundle"
      tar -xzf "${WORK_TMP}/stride-android-arm64-bundle.tar.gz" -C "${WORK_TMP}/bundle"
      chmod +x "${WORK_TMP}/bundle/patch-dotnet-android.sh"
      bash "${WORK_TMP}/bundle/patch-dotnet-android.sh" "${WORK_TMP}/bundle"
      rm -rf "${WORK_TMP}"

      touch /root/.bashrc
      if ! grep -qs "# stride-android-arm64 environment" /root/.bashrc; then
        cat <<'\''EOS'\'' >> /root/.bashrc

# stride-android-arm64 environment
export DOTNET_ROOT="/root/.dotnet"
export ANDROID_HOME="/root/android-sdk"
export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"
EOS
      fi
    '

  echo "==> Creating chroot launcher at ${LAUNCHER_PATH}..."
  mkdir -p /data/local/tmp
  cat <<EOF > "${LAUNCHER_PATH}"
#!/system/bin/sh
set -eu

CHROOT_DIR="${CHROOT_DIR}"

if [ "\$(id -u)" -ne 0 ]; then
  echo "ERROR: Run with root privileges: su -c ${LAUNCHER_PATH}" >&2
  exit 1
fi

is_mounted() {
  grep -qs " \$1 " /proc/mounts
}

mkdir -p "\${CHROOT_DIR}/proc" "\${CHROOT_DIR}/sys" "\${CHROOT_DIR}/dev" "\${CHROOT_DIR}/dev/pts"
is_mounted "\${CHROOT_DIR}/proc"    || mount -t proc proc "\${CHROOT_DIR}/proc"
is_mounted "\${CHROOT_DIR}/sys"     || mount -t sysfs sysfs "\${CHROOT_DIR}/sys"
is_mounted "\${CHROOT_DIR}/dev"     || mount -o bind /dev "\${CHROOT_DIR}/dev"
is_mounted "\${CHROOT_DIR}/dev/pts" || mount -o bind /dev/pts "\${CHROOT_DIR}/dev/pts"

if [ "\$#" -gt 0 ]; then
  if [ "\${1:-}" = "-c" ]; then
    shift
  fi
  exec chroot "\${CHROOT_DIR}" /usr/bin/env -i \
    HOME=/root \
    TERM="\${TERM:-xterm-256color}" \
    DOTNET_ROOT=/root/.dotnet \
    ANDROID_HOME=/root/android-sdk \
    PATH=/root/.dotnet:/root/.dotnet/tools:/root/android-sdk/cmdline-tools/latest/bin:/root/android-sdk/platform-tools:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    /bin/bash -lc "\$*"
else
  exec chroot "\${CHROOT_DIR}" /usr/bin/env -i \
    HOME=/root \
    TERM="\${TERM:-xterm-256color}" \
    DOTNET_ROOT=/root/.dotnet \
    ANDROID_HOME=/root/android-sdk \
    PATH=/root/.dotnet:/root/.dotnet/tools:/root/android-sdk/cmdline-tools/latest/bin:/root/android-sdk/platform-tools:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    /bin/bash -l
fi
EOF
  chmod +x "${LAUNCHER_PATH}"

  echo "==> Installation complete!"
  echo "    Enter the environment with: su -c ${LAUNCHER_PATH}"
}

if [ -d "/system/bin" ] && [ -f "/system/build.prop" ]; then
  install_android_chroot
else
  install_linux_direct
fi
