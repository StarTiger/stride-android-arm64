# stride-android-arm64

One-shot community installer and CI bundle builder for running **Stride 4.3.0** + **.NET 10 (`net10.0-android`)** natively on **ARM64 Linux** and **rooted Android devices** (KernelSU / Magisk / root — no Termux, no ADB, no Shizuku required).

## Quick Install (Rooted Android ARM64)

Run this single command from any root shell on your Android device:

```sh
su -c "curl -fsSL https://raw.githubusercontent.com/StarTiger/stride-android-arm64/main/install.sh | sh"
```

This will:
1. Verify your device is `aarch64` (ARM64) and running as `root`.
2. Download and bootstrap a minimal **Debian 12 Bookworm slim (`arm64v8`)** chroot at `/data/local/stride-linux`.
3. Install **.NET 10 (`arm64`)** and the `android` workload (`net10.0-android`).
4. Download the latest `stride-android-arm64-bundle.tar.gz` release and patch `Microsoft.Android.Sdk.Linux` with native ARM64 `aapt2`, `libMono.Unix.so`, `libzip.so` / `libZipSharpNative-3-3.so`, and LLVM `binutils`.
5. Create an executable launcher at `/data/local/tmp/stride-env`.

## Enter the Environment & Build a Stride 4.3.0 Android APK

Enter the chroot environment:

```sh
su -c /data/local/tmp/stride-env
```

Inside the environment, navigate to your Stride 4.3.0 Android project and publish a native ARM64 Android APK:

```bash
dotnet publish -c Release -f net10.0-android -r android-arm64
```

You can also run a one-off build command directly via the launcher:

```sh
su -c "/data/local/tmp/stride-env 'cd /path/to/MyStrideGame.Android && dotnet publish -c Release -f net10.0-android -r android-arm64'"
```

## Standard ARM64 Linux Install

On standard ARM64 Linux (Ubuntu, Debian, Fedora, etc.), run the same installer without chroot:

```bash
curl -fsSL https://raw.githubusercontent.com/StarTiger/stride-android-arm64/main/install.sh | sh
```

Then reload your shell environment:

```bash
source ~/.bashrc
dotnet publish -c Release -f net10.0-android -r android-arm64
```

## How Releases Are Built

Pushing a `v*` tag (or running **Actions → Build and Release ARM64 Bundle → Run workflow**) builds `stride-android-arm64-bundle.tar.gz` natively on `ubuntu-24.04-arm`:

- `scripts/build-arm64-glue.sh` — Compiles `libzip.so` + `libZipSharpNative-3-3.so` from `dotnet/android-libzipsharp`, builds an ARM64 `libMono.Unix.so` shim, and bundles ARM64 LLVM `binutils` (`lld`, `ld.lld`, `llc`, `llvm-mc`, `llvm-objcopy`, `llvm-strip`, `ld`, and an `as` wrapper).
- Downloads the latest `android-sdk-linux-arm64*.tar.gz` asset from [`zhuwanhong/android-sdk-linux-arm64`](https://github.com/zhuwanhong/android-sdk-linux-arm64).
- Packages `scripts/patch-dotnet-android.sh`, the ARM64 glue, and the ARM64 Android SDK into `stride-android-arm64-bundle.tar.gz` and publishes it alongside `install.sh` to GitHub Releases.
