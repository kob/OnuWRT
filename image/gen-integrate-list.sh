#!/bin/bash
# 从 v2/.config 自动生成 integrate.list 初版
# 规则：所有 =y 的包 → @compile 段；排除 bootloader/world 专属；自研包单列 @onu
# 生成后可人工增删（integrate.list 是独立配置文件，非 .config 派生实时依赖）
set -e
V2=/mnt/build2/onuwrt-sdk-v2
CFG=$V2/.config
OUT=$V2/image/integrate.list

# 排除清单（bootloader/world 专属 + 用户明确不要的 passwall/ssr-plus）
EXCLUDE='grub2|uboot|passwall|ssr-plus|shadowsocksr|v2ray|xray|trojan|helloworld'

# 从 =y 提取包名
grep -E '^CONFIG_PACKAGE_[^=]+=y$' "$CFG" \
  | sed 's/^CONFIG_PACKAGE_//; s/=y$//' \
  | grep -vE "^($EXCLUDE)" \
  | sort -u > /home/kob/.v2-all-pkgs

# 自研包（固定集成，单列）
grep -E '^(onu-|luci-app-onu)' /home/kob/.v2-all-pkgs > /home/kob/.v2-onu-pkgs
# 其余标准/依赖包
grep -vE '^(onu-|luci-app-onu)' /home/kob/.v2-all-pkgs > /home/kob/.v2-std-pkgs

{
echo "# OnuWRT v2 编译/整合清单（独立配置文件，可人工编辑）"
echo "# 生成: $(date +%Y-%m-%d) 从 .config 的 =y 包反推，排除 bootloader/passwall/ssr-plus"
echo "# 语法: @compile    段 = STEP1 要编译的包（make package/<name>/compile）"
echo "#       @integrate 段 = STEP2 要确保装进 rootfs 的包（逗号分隔白名单；留空=全部编译包）"
echo "#       @onu       段 = 固定集成的自研包（不可删）"
echo "# 说明: .config 决定「编译什么」，本文件决定「集成什么」，两者解耦。"
echo
echo "@compile"
cat /home/kob/.v2-std-pkgs
echo
echo "@onu"
cat /home/kob/.v2-onu-pkgs
echo
echo "@integrate"
echo "# 留空表示集成 @compile + @onu 全部包；如需裁剪，在此逐行列出包名"
} > "$OUT"

echo "生成 $OUT"
echo "  @compile $(wc -l < /home/kob/.v2-std-pkgs) 包"
echo "  @onu     $(wc -l < /home/kob/.v2-onu-pkgs) 包"
echo "  --- @onu 清单 ---"
cat /home/kob/.v2-onu-pkgs
