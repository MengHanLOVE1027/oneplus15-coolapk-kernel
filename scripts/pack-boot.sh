#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${1:-$ROOT_DIR/build-output/Image}"
OUT_IMG="${2:-$ROOT_DIR/build-output/boot.img}"
PLATFORM_DIR="${PLATFORM_DIR:-$ROOT_DIR/work/oneplus15-sm8850-oos-kernel}"
KERNEL_PLATFORM="$PLATFORM_DIR/kernel_platform"

if [ ! -f "$IMAGE" ]; then
  echo "找不到内核 Image：$IMAGE" >&2
  exit 1
fi

MKBOOTIMG="$KERNEL_PLATFORM/tools/mkbootimg/mkbootimg.py"
AVBTOOL=""
for candidate in \
  "$KERNEL_PLATFORM/prebuilts/kernel-build-tools/linux-x86/bin/avbtool" \
  "$KERNEL_PLATFORM/prebuilts/kernel-build-tools/linux_musl-x86/bin/avbtool" \
  "$KERNEL_PLATFORM/build/kernel/build-tools/path/linux-x86/avbtool"; do
  if [ -x "$candidate" ]; then
    AVBTOOL="$candidate"
    break
  fi
done
KEY="$KERNEL_PLATFORM/tools/mkbootimg/gki/testdata/testkey_rsa4096.pem"

for f in "$MKBOOTIMG" "$AVBTOOL" "$KEY"; do
  if [ -z "$f" ] || [ ! -f "$f" ]; then
    echo "缺少打包所需文件：$f" >&2
    exit 1
  fi
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
UNSIGNED="$TMP_DIR/boot_unsigned.img"
OUT_DIR="$(dirname "$OUT_IMG")"
mkdir -p "$OUT_DIR"

python3 "$MKBOOTIMG" --header_version 4 --kernel "$IMAGE" --output "$UNSIGNED"

"$AVBTOOL" add_hash_footer \
  --image "$UNSIGNED" \
  --partition_size 100663296 \
  --partition_name boot \
  --key "$KEY" \
  --algorithm SHA256_RSA4096 \
  --salt d582275dc72845b151371ec596e6345d \
  --prop com.android.build.boot.os_version:16 \
  --prop com.android.build.boot.fingerprint:qti/canoe/canoe:16/BP2A.250605.015/1795549749617:user/release-keys \
  --prop com.android.build.boot.security_patch:2026-12-01

mv "$UNSIGNED" "$OUT_IMG"

"$AVBTOOL" verify_image --image "$OUT_IMG"
echo "已生成 boot.img：$OUT_IMG"
sha256sum "$IMAGE" "$OUT_IMG"