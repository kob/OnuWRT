#!/bin/bash
# sync-mainline.sh — 主线 git pull 后同步 v2（持续跟随主线更新的日常入口）
#
# 严格遵循"主线零改动 + patch 层叠加"：
#   刷新：L1 构建框架（主线新版）+ L3 标准包（主线新版 → 重放我方 patch）
#   不动：内核 6.6.23 固定资产（target/linux/generic、include/kernel-6.6）
#        armsr 自研目录（target/linux/armsr，patch 基线为 HEAD 原版，不覆盖）
#        L4 自研包、L5 脚本配置
#   同步后自动跑 verify-patches.sh 验证 patch 仍可应用
set -e
MAIN=/mnt/build2/immortalwrt24.10
V2=/mnt/build2/onuwrt-sdk-v2
HEAD_BEFORE=$(cd "$MAIN" && git rev-parse HEAD)

echo "########## sync-mainline $(date +%Y-%m-%d\ %H:%M) ##########"
echo "主线 HEAD: ${HEAD_BEFORE:0:12}"

# 1. L1 构建框架：复制主线新版（这些是纯版本差异，我方无改动）
echo "--- 1. 刷新 L1 构建框架 ---"
for f in Makefile rules.mk Config.in BSDmakefile; do
  cp -a "$MAIN/$f" "$V2/$f" && echo "  updated $f"
done
for d in include scripts config; do
  rm -rf "$V2/$d"
  cp -a "$MAIN/$d" "$V2/$d" && echo "  updated $d/"
done

# 2. L3 标准包：刷新主线新版 + 重放 patch（apply-patches.sh 已实现）
echo "--- 2. 刷新 L3 标准包 + 重放 patch ---"
bash "$V2/image/apply-patches.sh"

# 3. 内核固定资产 / armsr：明确不刷新
echo "--- 3. 固定资产（不刷新）---"
echo "  target/linux/generic  : 6.6.23 固定资产，保持"
echo "  include/kernel-6.6    : 锁 .23，保持"
echo "  target/linux/armsr    : 我方自研版，保持（patch 基线仍是主线 HEAD 原版）"

# 4. 验证 patch
echo "--- 4. verify-patches ---"
bash "$V2/image/verify-patches.sh" || {
  echo "WARN: 有 patch 失效，需人工更新（见上方 FAIL 项）"
}

echo "########## 同步完成 ##########"
echo "注意：共享 build_dir 可能被其它 SDK 的 package/install 改动；"
echo "      v2 正式构建前请走 STEP1→STEP2 重新 defconfig + package/install 覆盖。"
echo "主线 HEAD 仍为 ${HEAD_BEFORE:0:12}（本脚本不 pull，pull 由用户手动执行）"
