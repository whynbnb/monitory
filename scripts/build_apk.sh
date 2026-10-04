#!/usr/bin/env bash
# 一键构建 Android APK：先编译 Rust 内核，再打包 Flutter。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MODE="${1:-debug}"      # debug | release | split
ABI="${2:-arm64}"       # arm64 | all

case "$MODE" in
  release) FLAGS="--release" ;;
  split)   FLAGS="--release --split-per-abi" ;;
  *)       FLAGS="--debug" ;;
esac

case "$ABI" in
  all) TARGETS="" ;;
  *)   TARGETS="--target-platform android-arm64" ;;
esac

echo "==> [1/2] 编译 Rust 内核"
PROFILE=$([ "$MODE" = "debug" ] && echo debug || echo release)
"$ROOT/scripts/build_rust.sh" "$PROFILE"

echo "==> [2/2] 打包 Flutter APK ($MODE)"
if [ -f "$ROOT/.buildenv" ]; then
  # shellcheck disable=SC1091
  source "$ROOT/.buildenv"
fi
flutter build apk $FLAGS $TARGETS

echo "==> 完成，产物："
find "$ROOT/build/app/outputs/flutter-apk" -name '*.apk' -exec ls -lh {} \;
