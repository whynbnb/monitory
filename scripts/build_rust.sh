#!/usr/bin/env bash
# 构建 Rust 内核为 Android 各 ABI 的 .so，并放入 Flutter 的 jniLibs。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# 构建环境（代理 / SDK / NDK 路径）。.buildenv 属于本机配置，缺失时使用系统默认。
if [ -f "$ROOT/.buildenv" ]; then
  # shellcheck disable=SC1091
  source "$ROOT/.buildenv"
else
  : "${ANDROID_HOME:=${ANDROID_SDK_ROOT:-$HOME/Android/sdk}}"
  if [ -z "${ANDROID_NDK_HOME:-}" ]; then
    latest_ndk="$(ls -d "$ANDROID_HOME"/ndk/* 2>/dev/null | sort -V | tail -1 || true)"
    [ -n "$latest_ndk" ] && export ANDROID_NDK_HOME="$latest_ndk"
  fi
  export ANDROID_HOME ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"
fi
export PATH="$HOME/.cargo/bin:$PATH"

PROFILE="${1:-release}"
case "$PROFILE" in
  release) FLAG="--release" ;;
  debug)   FLAG="" ;;
  *) echo "用法: $0 [release|debug]"; exit 1 ;;
esac

ANDROID_API="${ANDROID_API:-24}"

TARGETS=(
  aarch64-linux-android      # arm64-v8a
  armv7-linux-androideabi    # armeabi-v7a
  x86_64-linux-android       # x86_64
)

# 确保 rust target 已安装
for t in "${TARGETS[@]}"; do
  rustup target add "$t" >/dev/null 2>&1 || true
done

echo ">> cargo ndk build ($PROFILE, api $ANDROID_API)"
cd "$ROOT/rust"
cargo ndk \
  --platform "$ANDROID_API" \
  -t arm64-v8a -t armeabi-v7a -t x86_64 \
  -o "$ROOT/android/app/src/main/jniLibs" \
  build $FLAG

echo ">> 产物:"
find "$ROOT/android/app/src/main/jniLibs" -name '*.so' -exec ls -lh {} \;
