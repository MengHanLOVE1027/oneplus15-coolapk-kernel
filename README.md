# 一加 15 自编译 GKI 内核（6.12.92-CoolApk@梦涵LOVE）

适用于一加 15 国行（PLK110 / 高通 SM8850 / ColorOS 17 / Android 17 / KMI6）的自编译 GKI 内核源码补丁与构建脚本。

当前仓库对应 **v7 版本**，内核版本串：

```text
6.12.92-CoolApk@梦涵LOVE #1 SMP PREEMPT Sat Dec 19 13:17:56 CST 2026
```

v7 已经在本机一加 15（ColorOS `PLK110_17.0.2.301(CN01)`，当前槽位 `a`）上通过 fastboot 刷入 `boot_a` 并正常开机，KernelSU root 正常；启动后 `dmesg` 中 `Bad page state / BUG / Oops / Kernel panic` 计数为 0，原厂模块符号 CRC 校验全部通过。

---

## 一、预编译成品与刷入

预编译文件发布在 GitHub Releases：

- 发布页：`https://github.com/MengHanLOVE1027/oneplus15-coolapk-kernel/releases/tag/v7-6.12.92-20261219`
- `boot.img`：可直接通过 fastboot 刷入 `boot_a`
- `AK3_OnePlus15_6.12.92_CoolApk_2026-12-19_v7_refcountfix.zip`：备用 AnyKernel3 刷入包
- `manifest.json`、`SHA256SUMS`：校验与构建记录

刷入前请先备份当前可开机的 `boot_a`，并且只操作 boot 相关分区：

```bash
adb devices
adb shell su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/boot_a_backup.img'
adb pull /sdcard/boot_a_backup.img

adb reboot bootloader
fastboot devices
fastboot flash boot_a boot.img
fastboot reboot
```

校验当前内核版本：

```bash
adb shell cat /proc/version
adb shell id
```

> 注意：本仓库的 `boot.img` 使用 AOSP 测试密钥重新签名 AVB（与原厂 OEM 密钥不同），仅建议在已解锁 bootloader 的对应固件版本上使用。不要刷入 `init_boot`、`vendor_boot`、`vbmeta` 等其他分区。

---

## 二、功能与修改说明

本内核基于 Android 通用内核 **6.12.92**（`android16-6.12.92_r00`），并合并一加 15 ColorOS 17 平台集成代码，主要修改如下。

### 1. KernelSU 内置驱动

- 位置：`kernel_platform/common/drivers/kernelsu/`
- 版本：KernelSU `v3.3.2`，内核内置版本号 `KSU_VERSION=32767`
- 配置：`CONFIG_KSU=y`
- 说明：采用内置方案，不依赖外部可加载模块；需要搭配匹配版本号的 KernelSU 管理器使用。

### 2. SUSFS v2.4.0

- 位置：`fs/susfs.c`、`include/linux/susfs.h`、`include/linux/susfs_def.h` 及相关 hook
- 版本：`SUSFS_VERSION "v2.4.0"`
- 已启用配置：`CONFIG_KSU_SUSFS=y`、`CONFIG_KSU_SUSFS_SUS_PATH=y`、`CONFIG_KSU_SUSFS_SUS_MOUNT=y`、`CONFIG_KSU_SUSFS_SUS_KSTAT=y`、`CONFIG_KSU_SUSFS_SUS_MAP=y`、`CONFIG_KSU_SUSFS_OPEN_REDIRECT=y`、`CONFIG_KSU_SUSFS_SPOOF_UNAME=y` 等
- 修复：`mm/memory.c` 中 `get_user_pages_remote` 的 `SUS_MAP` 判断顺序调整为先获取 VMA/页面再检查 `SUSFS_IS_INODE_SUS_MAP`，避免空指针解引用和错误路径泄漏。

### 3. DroidSpaces 所需内核配置

在 `arch/arm64/configs/gki_defconfig` 中补齐 DroidSpaces 容器运行所需选项：

- 命名空间：`CONFIG_USER_NS=y`、`CONFIG_PID_NS=y`、`CONFIG_UTS_NS=y`、`CONFIG_IPC_NS=y`、`CONFIG_NET_NS=y`
- IPC：`CONFIG_SYSVIPC=y`、`CONFIG_POSIX_MQUEUE=y`
- 进程限制：`CONFIG_CGROUP_PIDS=y`
- 设备与文件系统：`CONFIG_DEVTMPFS=y`、`CONFIG_TMPFS_POSIX_ACL=y`
- 网络：`CONFIG_IP_SET=y`、`CONFIG_IP_SET_HASH_IP=y`、`CONFIG_IP_SET_HASH_NET=y`、`CONFIG_NETFILTER_XT_SET=y`、`CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y`、`CONFIG_NETFILTER_XT_MATCH_RECENT=y`、`CONFIG_IP6_NF_NAT=y`、`CONFIG_IP6_NF_TARGET_MASQUERADE=y`、`CONFIG_MACVLAN=y`

### 4. KMI6 兼容的 CGROUP_PIDS 实现

- 位置：`include/linux/cgroup-defs.h`、`include/linux/cgroup_subsys.h`、`kernel/cgroup/cgroup.c`、`kernel/cgroup/Makefile`
- 原因：标准 `kernel/cgroup/pids.c` 会注册新的 `cgroup_subsys_id`，导致 `CGROUP_SUBSYS_COUNT` 以及 `struct cgroup` / `struct css_set` 内联数组长度变化，从而改变大量导出符号的 modversions CRC，原厂 KMI6 模块无法加载。
- 方案：不在 `include/linux/cgroup_subsys.h` 中注册 `SUBSYS(pids)`，而是在原本不透明保留区 `struct cgroup_kmi_ext_info` 中增加 pids 计数、上限、峰值和事件统计字段，在 `cgroup.c` 中直接 hook fork、exit、迁移流程。
- 对外接口：`pids.max`、`pids.current`、`pids.peak`、`pids.events`、`pids.events.local`；`cgroup.controllers` 会显示 `pids`，向 `cgroup.subtree_control` 写入 `+pids` / `-pids` 可正常接受。

### 5. SYSVIPC 在 KMI6 下的 KABI 兼容处理

- 位置：`include/linux/sched.h`、`ipc/msgutil.c`、`ipc/namespace.c`、`kernel/exit.c`、`kernel/ptrace.c`、`rust/Makefile`
- 说明：开启 `CONFIG_SYSVIPC` 后，为了不改变 `task_struct` 布局和导出符号 CRC：
  - `sysvsem`、`sysvshm` 通过 `ANDROID_KABI_IGNORE` 放入 `task_struct` 原有的 `se` 对齐空隙，并增加编译期偏移断言检查。
  - `task_struct` 原 KABI 保留位恢复为 `ANDROID_KABI_RESERVE(3)`，原来占用的 `user_dumpable` 改为读写保留位标志，新增 `task_user_dumpable()` / `task_set_user_dumpable()` 辅助函数，`kernel/exit.c`、`kernel/ptrace.c` 同步适配。
  - Rust bindgen 参数增加 `--no-default sysv_sem --no-default sysv_shm`，避免生成冲突绑定。
  - 导出 `init_ipc_ns` 和 `put_ipc_ns` 供原厂模块使用。

### 6. 其他 KABI 布局兼容修正

- `drivers/memory/tegra/mc.c`、`include/soc/tegra/mc.h`：增加 `ANDROID_KABI_BYTE_SIZE(tegra_mc_soc, 112)` 并通过 `ANDROID_KABI_IGNORE` 保持结构体字段布局，避免开启新配置后改变相关符号 CRC。
- `BUILD.bazel`：`module_implicit_outs = []`，只构建内核镜像本体，不隐式收集 GKI 模块输出。
- `arch/arm64/configs/gki_defconfig`：`CONFIG_MODULE_SIG_PROTECT` 关闭，`MODULE_SIG_PROTECT_LIST` 置空；使用 ColorOS 原厂模块签名证书 `CONFIG_SYSTEM_TRUSTED_KEYS="certs/coloros17_0_1_201_stock_gki_module_signing.pem"`，保证原厂模块可正常加载。

### 7. 原厂模块兼容补丁

- **sched_assist 越界修复**（`kernel/module/main.c`）  
  在 `oplus_bsp_sched_assist` 模块加载时，把其 `update_ddl_hit_history()` 入口跳转到带边界检查的 `update_ddl_hit_history_new()`，对 `p->pid` 做 `0 < pid < PID_MAX_DEFAULT` 检查，避免在 PID 命名空间下 pid 超出 `ddl_sdata[PID_MAX_DEFAULT]` 数组范围造成越界访问。

- **midas 幽灵任务补丁**（`kernel/pid.c`）  
  初始化一个静态 `ghost_task` 哨兵任务；当调用栈来自 `oplus_bsp_midas` 且 `find_task_by_vpid()` 查不到任务时，返回 `ghost_task`，避免 midas 模块因空指针或无效任务而崩溃。

### 8. 安全补丁回移

- **CVE-2026-143528**（`lib/xarray.c`）：修复 `xas_find()` 在多索引项拆分时 index 向前回跳导致跳过节点的问题。
- **CVE-2026-143568**（`mm/filemap.c`）：修复 `filemap_map_pages()` 中 `xas.xa_index` 回退时 `vmf->pte` 指针越出页表范围的问题。

### 9. 自动重启根因修复（v7 核心）

- 位置：`mm/page_alloc.c`、`mm/compaction.c`
- 问题现象：v3 至 v6 在使用中会逐渐卡顿、无响应并自动重启；v6 监听日志中共出现 120 条 `BUG: Bad page state`，分两次、每次 60 条，坏页均表现为 `refcount:0` 且 `mapcount:1` 或 `mapping` 非空。
- 根因：6.12.92 把 `set_page_refcounted()` 从 `post_alloc_hook()` 移到了 `prep_new_page()` 等核心调用点；原厂 `oplus_bsp_uxmem_opt.ko` 和 `zram.ko` 通过 `post_alloc_hook_dup` 直接调用 `post_alloc_hook()`，绕过了 `prep_new_page()`，导致它们返回给系统的页面引用计数为 0，进入 LRU 批处理后被误释放，触发 `Bad page state` 并卡死重启。
- 修复：
  - 在 `post_alloc_hook()` 内恢复调用 `set_page_refcounted(page)`（恢复 6.12.69 语义）。
  - 删除 `prep_new_page()`、`split_free_pages()`、`mark_allocated_noprof()`、`compaction_alloc_noprof()` 中新增的重复 `set_page_refcounted()` 调用。

### 10. 性能与调度默认配置

- 默认拥塞控制：`CONFIG_DEFAULT_TCP_CONG="bbr"`、`CONFIG_DEFAULT_BBR=y`、`CONFIG_TCP_CONG_BBR=y`
- ZRAM 默认压缩：`CONFIG_ZRAM_DEF_COMP="lz4"`、`CONFIG_ZRAM_DEF_COMP_LZ4=y`、`CONFIG_ZRAM_BACKEND_LZ4=y`
- 队列调度：`CONFIG_NET_SCH_FQ=y`、`CONFIG_NET_SCH_FQ_CODEL=y`
- 新增 ADIOS I/O 调度器（`block/adios.c`、`block/Kconfig.iosched`、`block/Makefile`，配置 `CONFIG_MQ_IOSCHED_ADIOS=y`）
- 其他网络过滤配置：`CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y`、`CONFIG_NETFILTER_XT_MATCH_RECENT=y` 等按需启用

### 11. 版本名与构建时间

- `Makefile`：`EXTRAVERSION = -CoolApk@梦涵LOVE`
- `scripts/setlocalversion`：只输出 `${KERNELVERSION}`，不再附带 git 提交哈希，保证版本串格式为 `6.12.92-CoolApk@梦涵LOVE`
- `kernel_platform/build/kernel/_setup_env.sh`：`TZ` 改为 `Asia/Shanghai`（北京时间 UTC+8）
- 构建脚本默认将当前执行时间写入 `SOURCE_DATE_EPOCH`，所以内核版本串末尾的构建时间为实际执行构建时的北京时间

### 12. 校验结果

- KMI 符号列表违例：0 字节
- 原厂 1069 个模块符号 CRC：55542 条全部匹配，0 不匹配，0 个模块异常
- AVB `verify_image`：通过
- v7 刷入后：ADB 启动正常，`uid=0`、`u:r:ksu:s0`，`dmesg` 无 `Bad page state` / `BUG` / `Oops` / `Kernel panic`

---

## 三、仓库结构

```text
.
├── README.md
├── LICENSE
├── patches/
│   └── 0001-oneplus15-6.12.92-coolapk.patch   # 相对 AOSP android16-6.12.92_r00 的完整源码补丁
├── configs/
│   └── kernel.config                           # v7 最终生效的内核配置（供核对）
├── docs/
│   ├── v7-manifest.json                        # v7 构建与校验记录
│   └── v7-refcount-fix.patch                   # 仅包含 v7 引用计数修复的小补丁
└── scripts/
    ├── build.sh                                # 一键拉取源码、打补丁、编译、打包 boot.img
    ├── fetch-prebuilts.sh                      # 下载构建所需预编译工具链
    └── pack-boot.sh                            # 用 Image 生成并签名带 AVB 的 boot.img
```

> `patches/0001-oneplus15-6.12.92-coolapk.patch` 已经包含 SUSFS v2.4.0、KernelSU 内置驱动、DroidSpaces 配置、KMI6 兼容改动、原厂模块兼容补丁、安全补丁及全部 v7 修复；应用后就得到与已验证 v7 完全一致的源码树（仅不包含编辑器配置 `.vscode` 等非构建文件）。

---

## 四、克隆后本地编译

### 1. 环境要求

- 操作系统：Ubuntu 22.04 / 24.04（或 Windows 下的 WSL2 Ubuntu），x86_64
- 磁盘：至少预留 40 GB 可用空间（预编译工具链约 19 GB，源码约 1.7 GB，Bazel 缓存与输出会继续占用空间；建议 60 GB 以上）
- 内存：建议 16 GB 及以上
- 网络：需要能访问 GitHub、`android.googlesource.com`、`git.codelinaro.org`
- 依赖工具：

```bash
sudo apt-get update
sudo apt-get install -y git curl tar xz-utils bzip2 zip unzip python3 rsync
```

> 建议把仓库和编译目录放在 WSL 的 Linux 文件系统（例如 `~/`），不要放在 `/mnt/c` 下，避免权限和性能问题。

### 2. 一键编译

```bash
git clone https://github.com/MengHanLOVE1027/oneplus15-coolapk-kernel.git
cd oneplus15-coolapk-kernel

# 需要代理时先设置代理，例如：
# export HTTP_PROXY=http://127.0.0.1:7890
# export HTTPS_PROXY=http://127.0.0.1:7890

bash scripts/build.sh
```

脚本会自动完成：

1. 按固定提交 `6cea96b68c5d7d968e7fc641448b518cbf863460` 拉取一加 15 平台集成仓库 `travismills82/oneplus15-sm8850-oos-kernel` 到 `work/oneplus15-sm8850-oos-kernel`；
2. 下载 AOSP `android16-6.12.92_r00` 源码归档到 `work/stock-android16-6.12.92_r00`；
3. 用 6.12.92 源码替换 `kernel_platform/common`，并应用 `patches/0001-oneplus15-6.12.92-coolapk.patch`；
4. 将 `kernel_platform/build/kernel/_setup_env.sh` 的时区改为 `Asia/Shanghai`，并建立 `build/prebuilts` 软链接；
5. 下载构建所需预编译工具链到 `kernel_platform/prebuilts`（首次约 19 GB，已存在会自动跳过）；
6. 以当前执行时间（北京时间）作为 `SOURCE_DATE_EPOCH`，使用 Bazel 编译 `//common:kernel_aarch64`；
7. 将产物复制到 `build-output/Image`、`build-output/kernel.config`，并调用 `scripts/pack-boot.sh` 生成 `build-output/boot.img`。

常用环境变量：

```bash
JOBS=8 bash scripts/build.sh                     # 限制并行编译任务数
WORK_DIR=/data/op15-build bash scripts/build.sh  # 指定编译工作目录
SOURCE_DATE_EPOCH=1797657476 bash scripts/build.sh # 指定版本串中的构建时间戳
```

编译完成后查看输出：

```bash
ls -lh build-output/
cat build-output/SHA256SUMS
strings build-output/Image | grep -m1 'Linux version 6.12.92'
```

增量重新编译（已拉取源码和工具链后）通常只需 1 分钟左右（实测 10 并行任务约 58 秒）。

### 3. 手动分步编译（可选）

如果不使用 `scripts/build.sh`，可以按下面的步骤手动执行：

```bash
ROOT_DIR=$(pwd)
WORK_DIR=$ROOT_DIR/work
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# 1) 拉取平台集成仓库并固定提交
git init platform
cd platform
git remote add origin https://github.com/travismills82/oneplus15-sm8850-oos-kernel.git
git fetch --depth 1 origin 6cea96b68c5d7d968e7fc641448b518cbf863460
git checkout --detach FETCH_HEAD
cd "$WORK_DIR"

# 2) 下载并解压 AOSP 6.12.92 源码
curl -fL -o common-6.12.92.tar.gz \
  "https://android.googlesource.com/kernel/common/+archive/refs/tags/android16-6.12.92_r00.tar.gz"
mkdir -p stock-6.12.92
tar -xzf common-6.12.92.tar.gz -C stock-6.12.92

# 3) 替换 common 并应用补丁
rm -rf "$WORK_DIR/platform/kernel_platform/common"
cp -a "$WORK_DIR/stock-6.12.92" "$WORK_DIR/platform/kernel_platform/common"
cd "$WORK_DIR/platform/kernel_platform/common"
git apply -p1 "$ROOT_DIR/patches/0001-oneplus15-6.12.92-coolapk.patch"

# 4) 调整时区和预编译工具链软链接
cd "$WORK_DIR/platform/kernel_platform"
sed -i 's/^export TZ=UTC$/export TZ=Asia\/Shanghai/' build/kernel/_setup_env.sh
mkdir -p build/prebuilts
ln -sfn ../../prebuilts/build-tools build/prebuilts/build-tools
ln -sfn ../../prebuilts/clang-tools build/prebuilts/clang-tools
ln -sfn ../../prebuilts/kernel-build-tools build/prebuilts/kernel-build-tools

# 5) 下载预编译工具链
bash "$ROOT_DIR/scripts/fetch-prebuilts.sh" "$WORK_DIR/platform/kernel_platform"

# 6) 编译
export TZ=Asia/Shanghai
export SOURCE_DATE_EPOCH=$(date +%s)
tools/bazel --output_user_root="$WORK_DIR/bazel" build \
  --jobs=10 --config=local --allow_undeclared_modules \
  --cache_dir="$WORK_DIR/bazel-cache" --show_progress_rate_limit=15 \
  //common:kernel_aarch64

# 7) 复制产物并打包 boot.img
mkdir -p "$ROOT_DIR/build-output"
cp bazel-bin/common/kernel_aarch64/Image "$ROOT_DIR/build-output/Image"
cp bazel-bin/common/kernel_aarch64/kernel_aarch64_dot_config "$ROOT_DIR/build-output/kernel.config"
PLATFORM_DIR="$WORK_DIR/platform" bash "$ROOT_DIR/scripts/pack-boot.sh" \
  "$ROOT_DIR/build-output/Image" "$ROOT_DIR/build-output/boot.img"
```

### 4. 单独重新打包 boot.img

已有 `Image` 时，可直接执行：

```bash
bash scripts/pack-boot.sh build-output/Image build-output/boot.img
```

脚本使用 `kernel_platform/tools/mkbootimg/mkbootimg.py` 按头版本 4 打包，并使用 `avbtool` 以 AOSP 测试密钥写入 AVB footer（`partition_size=100663296`、`partition_name=boot`、`SHA256_RSA4096`、salt `d582275dc72845b151371ec596e6345d`，与原厂 boot 的 AVB 元数据保持一致），最后自动执行 `verify_image` 校验并输出 SHA256。

---

## 五、已验证环境与注意事项

- 设备：一加 15 国行 `PLK110`
- 系统：ColorOS `PLK110_17.0.2.301(CN01)`，Android 17，活动槽位 `a`
- 内核：GKI 6.12.92，KMI 代际 6
- bootloader：已解锁
- 原厂 stock boot 备份 SHA256：`b2db2379e0ee57ec01e5980a59119fb523004ddf9fac9e3622d01f7f9981257b`
- 刷入 v7 前可开机 v6 boot 备份 SHA256：`ae3d58d5ba29a5f457f1bc70f5eca6c7739dcdcc1540ff031e780bf2ead334ec`

注意事项：

1. 不同 ColorOS 固件版本的 boot 镜像和模块契约可能不同，不要跨版本刷入；
2. `pack-boot.sh` 使用 AOSP 开发测试密钥签名 AVB，不是原厂 OEM 密钥；虽然本机已验证可正常开机，但建议始终保留可回滚的 stock boot；
3. 只允许操作 `boot_a` / `boot_b` 等 boot 相关分区，不要动 `init_boot`、`vendor_boot`、`vbmeta`、`dtbo` 等其他分区；
4. 预编译工具链体积较大（约 19 GB），首次构建耗时主要取决于下载速度；如果上游平台仓库更新导致编译失败，请确认使用 README 中固定的提交 `6cea96b68c5d7d968e7fc641448b518cbf863460`；
5. 本仓库的 `patches/0001-oneplus15-6.12.92-coolapk.patch` 是基于 AOSP `android16-6.12.92_r00` 生成的完整补丁，里面同时包含让一加 15 ColorOS 17 平台集成目录能够配合 6.12.92 源码编译的基线文件改动，请勿只挑选其中部分文件应用。

---

## 六、参考与致谢

- Android 通用内核：`https://android.googlesource.com/kernel/common`，标签 `android16-6.12.92_r00`
- 一加 15 平台集成仓库：`https://github.com/travismills82/oneplus15-sm8850-oos-kernel`，提交 `6cea96b68c5d7d968e7fc641448b518cbf863460`
- KernelSU：`https://github.com/tiann/KernelSU`，版本 `v3.3.2`（内核版本号 32767）
- SUSFS：`https://gitlab.com/simonpunk/susfs4ksu`，版本 `v2.4.0`
- DroidSpaces 内核补丁参考：`https://github.com/Goldzxcbug/Droidspaces_Kernel_patch`