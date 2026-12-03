#!/bin/bash
# verify-patches.sh — 主线更新后校验所有我方 patch 是否仍可应用
# 原理：对每个 patch 建一个临时工作树，放入"主线当前基线"对应文件，
#       用 patch -p1 --dry-run 验证；报告 PASS / FAIL，不改动任何真实文件。
# 基线：
#   L2 patches/target/          → 主线 git HEAD:target/linux/armsr/<file>
#   L3 patches/packages/<pkg>/  → 主线工作区 package/<pkg>/<file>（v2 复制源）
set -u
MAIN=/mnt/build2/immortalwrt24.10
V2=/mnt/build2/onuwrt-sdk-v2
P=$V2/patches
T=/home/kob/.verify-patches-$$
rm -rf "$T"; mkdir -p "$T"
pass=0; fail=0

# 从 patch 头解析目标文件路径（取 --- a/ 那一行）
target_of() {
  grep -m1 '^--- a/' "$1" | sed 's#^--- a/##'
}

verify_one() {
  local patch="$1" layer="$2"
  local tgt
  tgt=$(target_of "$patch")
  [ -n "$tgt" ] || { echo "  WARN $layer/$(basename "$patch"): 无法解析目标路径"; fail=$((fail+1)); return; }
  local basefile=""
  if [ "$layer" = "target" ]; then
    # tgt = target/linux/armsr/<file>，从 git HEAD 取
    mkdir -p "$T/$(dirname "$tgt")"
    cd "$MAIN" && git show "HEAD:$tgt" > "$T/$tgt" 2>/dev/null && basefile="$T/$tgt"
  else
    # tgt = package/<pkg>/<file>，从主线工作区取
    if [ -f "$MAIN/$tgt" ]; then
      mkdir -p "$T/$(dirname "$tgt")"
      cp "$MAIN/$tgt" "$T/$tgt" && basefile="$T/$tgt"
    fi
  fi
  if [ -z "$basefile" ]; then
    echo "  FAIL $layer/$(basename "$patch"): 基线文件不存在 ($tgt)"
    fail=$((fail+1)); return
  fi
  if (cd "$T" && patch -p1 --dry-run --batch < "$patch" >/dev/null 2>&1); then
    echo "  PASS $layer/$(basename "$patch")"
    pass=$((pass+1))
  else
    echo "  FAIL $layer/$(basename "$patch")  — 主线已变更或 patch 失效"
    fail=$((fail+1))
  fi
}

echo "########## verify-patches $(date +%Y-%m-%d\ %H:%M) ##########"
echo "主线 HEAD: $(cd "$MAIN" && git rev-parse --short HEAD)"
echo "--- L2 target patch ---"
for p in "$P"/target/*.patch; do [ -f "$p" ] && verify_one "$p" target; done
echo "--- L3 packages patch ---"
for d in "$P"/packages/*/; do
  [ -d "$d" ] || continue
  for p in "$d"/*.patch; do [ -f "$p" ] && verify_one "$p" packages; done
done
echo "########## RESULT: PASS=$pass FAIL=$fail ##########"
rm -rf "$T"
[ "$fail" -eq 0 ]
