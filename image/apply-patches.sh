#!/bin/bash
# v2 L3 标准包同步 + patch 重放（主线 pull 后运行）
# 作用：从主线刷新 9 个标准包到主线新版，然后重放 patches/packages/ 下全部自研 patch
# 主线目录零改动；幂等可重复运行
set -e
MAIN=/mnt/build2/immortalwrt24.10
V2=/mnt/build2/onuwrt-sdk-v2
PKGS="base-files boot devel firmware kernel libs network system utils"

echo "########## L3 标准包同步 + patch 重放 ##########"
[ -d "$MAIN/package/base-files" ] || { echo "ERROR: 主线不存在"; exit 1; }

# 1. 从主线刷新标准包（先删后拷，保证是干净主线新版）
echo "--- 1. 刷新 9 个标准包（主线新版）---"
for d in $PKGS; do
  rm -rf "$V2/package/$d"
  cp -a "$MAIN/package/$d" "$V2/package/$d"
  echo "  refreshed $d"
done

# 2. 重放 patches/packages/ 下全部 patch（按目录名=包名，文件名排序）
echo "--- 2. 重放自研 patch ---"
count=0
for pkgdir in "$V2"/patches/packages/*/; do
  [ -d "$pkgdir" ] || continue
  pkg=$(basename "$pkgdir")
  [ -d "$V2/package/$pkg" ] || { echo "  SKIP $pkg (包目录不存在)"; continue; }
  for p in "$pkgdir"/*.patch; do
    [ -f "$p" ] || continue
    # patch 头是 a/package/<pkg>/...，-p1 落到 package/<pkg>/...
    # 先 cd 到 v2 根再 patch（不用 -d，避免 --forward/stdin 交互异常）
    if (cd "$V2" && patch -p1 --batch < "$p" >/dev/null 2>&1); then
      echo "  APPLIED $pkg/$(basename "$p")"
      count=$((count+1))
    else
      echo "  WARN  $pkg/$(basename "$p") 无法应用（可能主线已含此改动，请人工核查）"
    fi
  done
done
echo "--- 完成：应用 $count 个 patch ---"

# 3. 校验关键 marker
echo "--- 3. 关键 marker 校验 ---"
grep -q "telnetadmin:" "$V2/package/base-files/files/etc/passwd" && echo "  OK telnetadmin" || echo "  MISS telnetadmin"
grep -q "service_data()" "$V2/package/base-files/files/etc/rc.common" && echo "  OK service_data" || echo "  MISS service_data"
echo "########## 完成 ##########"
