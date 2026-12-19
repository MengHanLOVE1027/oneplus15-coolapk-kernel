#!/usr/bin/env bash
set -euo pipefail

PLATFORM_DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/work/oneplus15-sm8850-oos-kernel/kernel_platform}"
PREBUILTS_DIR="$PLATFORM_DIR/prebuilts"
MARKER="$PREBUILTS_DIR/.fetch_done"

if [ -f "$MARKER" ]; then
  echo "预编译工具链已存在，跳过下载：$PREBUILTS_DIR"
  exit 0
fi

LOG="$PLATFORM_DIR/prebuilts-fetch.log"
: > "$LOG"
mkdir -p "$PREBUILTS_DIR"

fetch_one() {
  path="$1"; name="$2"; rev="$3"; base="$4"
  d="$PLATFORM_DIR/$path"
  if [ -d "$d" ] && [ -n "$(ls -A "$d" 2>/dev/null)" ]; then
    echo "SKIP $path" >> "$LOG"
    return 0
  fi
  rm -rf "$d"
  mkdir -p "$d"
  cd "$d" || { echo "FAIL mkdir $path" >> "$LOG"; return 1; }
  git init -q
  git remote add origin "$base/$name"
  if git fetch -q --depth 1 origin "$rev" && git checkout -q FETCH_HEAD; then
    rm -rf .git
    echo "DONE $path $(du -sh . | cut -f1)" >> "$LOG"
  else
    echo "FAIL $path $rev" >> "$LOG"
    return 1
  fi
}

export -f fetch_one
export PLATFORM_DIR LOG PREBUILTS_DIR

{
  printf "%s\n" \
    "kernel_platform/prebuilts/kernel-build-tools|kernel/prebuilts/build-tools|811c6e2938d53b3c318d7635b03931601a68c765|https://android.googlesource.com" \
    "kernel_platform/prebuilts/build-tools|kernel_platform/prebuilts/build-tools|951b0e9b947327fe485b2553faef2ed34f8e148d|https://git.codelinaro.org/clo/la" \
    "kernel_platform/prebuilts/clang-tools|kernel_platform/prebuilts/clang-tools|8d2e8177f56ed0543cc8866ecad6f9f32f25fffe|https://git.codelinaro.org/clo/la" \
    "kernel_platform/prebuilts/rust|platform/prebuilts/rust|4c613cfb8c5ca9689614fb2110bfd03a2a2f641a|https://android.googlesource.com" \
    "kernel_platform/prebuilts/ndk-r26|kernel_platform/toolchain/prebuilts/ndk/r26|e535051ebc04204cec44bde38f62385d63180388|https://git.codelinaro.org/clo/la" \
    "kernel_platform/prebuilts/clang/host/linux-x86|kernelplatform/prebuilts-master/clang/host/linux-x86|e6e84a60b1b4b68ee7de5a66fa63fc95fe9fe131|https://git.codelinaro.org/clo/la" \
    "kernel_platform/prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.17-4.8|kernelplatform/prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.17-4.8|92f8fa6897cf88a2fe857287682a089e9b53dca5|https://git.codelinaro.org/clo/la" \
  | xargs -P 3 -I{} bash -c 'IFS="|" read -r p n r b <<< "{}"; fetch_one "$p" "$n" "$r" "$b"' || true
  echo "ALL_DONE" >> "$LOG"
} > "$PLATFORM_DIR/prebuilts-fetch.out" 2>&1

if grep -q "^FAIL" "$LOG"; then
  echo "预编译工具链下载存在失败项，请检查日志：$LOG" >&2
  grep "^FAIL" "$LOG" >&2
  exit 1
fi

touch "$MARKER"
echo "预编译工具链下载完成：$PREBUILTS_DIR"