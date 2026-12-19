#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/work}"
PLATFORM_DIR="$WORK_DIR/oneplus15-sm8850-oos-kernel"

UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/travismills82/oneplus15-sm8850-oos-kernel.git}"
UPSTREAM_COMMIT="${UPSTREAM_COMMIT:-6cea96b68c5d7d968e7fc641448b518cbf863460}"
KERNEL_TAG="${KERNEL_TAG:-android16-6.12.92_r00}"
KERNEL_URL="${KERNEL_URL:-https://android.googlesource.com/kernel/common/+archive/refs/tags/${KERNEL_TAG}.tar.gz}"
PATCH_FILE="$ROOT_DIR/patches/0001-oneplus15-6.12.92-coolapk.patch"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$WORK_DIR"

echo "==> 1/6 准备一加 15 平台集成仓库"
if [ ! -d "$PLATFORM_DIR/.git" ]; then
  git init -q "$PLATFORM_DIR"
  git -C "$PLATFORM_DIR" remote add origin "$UPSTREAM_URL"
  if git -C "$PLATFORM_DIR" fetch --depth 1 origin "$UPSTREAM_COMMIT"; then
    git -C "$PLATFORM_DIR" checkout -q --detach FETCH_HEAD
  else
    echo "按提交拉取失败，改用 main 分支（可能与已验证提交不同）"
    git -C "$PLATFORM_DIR" fetch --depth 1 origin main
    git -C "$PLATFORM_DIR" checkout -q --detach FETCH_HEAD
    echo "警告：当前 HEAD 为 $(git -C "$PLATFORM_DIR" rev-parse HEAD)，已验证提交为 $UPSTREAM_COMMIT"
  fi
else
  echo "平台集成仓库已存在：$PLATFORM_DIR"
fi

echo "==> 2/6 准备 6.12.92 内核源码并应用补丁"
COMMON_DIR="$PLATFORM_DIR/kernel_platform/common"
if [ ! -f "$COMMON_DIR/drivers/kernelsu/Kbuild" ] || ! grep -q 'CoolApk@梦涵LOVE' "$COMMON_DIR/Makefile" 2>/dev/null; then
  STOCK_DIR="$WORK_DIR/stock-$KERNEL_TAG"
  if [ ! -f "$STOCK_DIR/.ready" ]; then
    echo "下载 AOSP $KERNEL_TAG 源码归档..."
    rm -rf "$STOCK_DIR"
    mkdir -p "$STOCK_DIR"
    curl -fL --retry 3 "$KERNEL_URL" | tar -xz -C "$STOCK_DIR"
    touch "$STOCK_DIR/.ready"
  fi
  rm -rf "$COMMON_DIR"
  cp -a "$STOCK_DIR" "$COMMON_DIR"
  rm -f "$COMMON_DIR/.ready"
  echo "应用补丁：$PATCH_FILE"
  (cd "$COMMON_DIR" && git apply -p1 "$PATCH_FILE")
else
  echo "内核源码补丁已应用，跳过"
fi

echo "==> 3/6 调整构建时区并创建预编译目录软链接"
python3 - "$PLATFORM_DIR/kernel_platform/build/kernel/_setup_env.sh" <<'PY'
import sys
path = sys.argv[1]
text = open(path, "r", encoding="utf-8").read()
new = text.replace("export TZ=UTC\n", "export TZ=Asia/Shanghai\n")
if new != text:
    open(path, "w", encoding="utf-8").write(new)
PY

KP="$PLATFORM_DIR/kernel_platform"
mkdir -p "$KP/build/prebuilts"
ln -sfn ../../prebuilts/build-tools "$KP/build/prebuilts/build-tools"
ln -sfn ../../prebuilts/clang-tools "$KP/build/prebuilts/clang-tools"
ln -sfn ../../prebuilts/kernel-build-tools "$KP/build/prebuilts/kernel-build-tools"

echo "==> 4/6 准备预编译工具链"
bash "$ROOT_DIR/scripts/fetch-prebuilts.sh" "$KP"

echo "==> 5/6 编译内核（并行任务数：$JOBS）"
export TZ=Asia/Shanghai
export LC_ALL=C
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(date +%s)}"
echo "版本串构建时间（北京时间）：$(TZ=Asia/Shanghai date -d "@$SOURCE_DATE_EPOCH" '+%Y-%m-%d %H:%M:%S %Z')"

mkdir -p "$WORK_DIR/bazel" "$WORK_DIR/bazel-cache" "$ROOT_DIR/build-output"
cd "$KP"
tools/bazel --output_user_root="$WORK_DIR/bazel" build \
  --jobs="$JOBS" \
  --config=local \
  --allow_undeclared_modules \
  --cache_dir="$WORK_DIR/bazel-cache" \
  --show_progress_rate_limit=15 \
  //common:kernel_aarch64

echo "==> 6/6 复制产物并打包 boot.img"
OUT_DIR="$ROOT_DIR/build-output"
cp "$KP/bazel-bin/common/kernel_aarch64/Image" "$OUT_DIR/Image"
cp "$KP/bazel-bin/common/kernel_aarch64/kernel_aarch64_dot_config" "$OUT_DIR/kernel.config"
cp "$KP/bazel-bin/common/kernel_aarch64_kmi_symbol_list_violations/kernel_aarch64_kmi_symbol_list_violations_checked" "$OUT_DIR/kmi_violations.txt" 2>/dev/null || true

PLATFORM_DIR="$PLATFORM_DIR" bash "$ROOT_DIR/scripts/pack-boot.sh" "$OUT_DIR/Image" "$OUT_DIR/boot.img"
sha256sum "$OUT_DIR/Image" "$OUT_DIR/boot.img" "$OUT_DIR/kernel.config" > "$OUT_DIR/SHA256SUMS"

python3 - "$OUT_DIR/Image" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
i = data.find(b"Linux version 6.12.92")
if i >= 0:
    print(data[i:i+300].split(b"\0", 1)[0].decode("utf-8", "replace"))
PY

echo "编译完成，输出目录：$OUT_DIR"