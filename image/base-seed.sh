#!/bin/bash
# 生成纯净 imm base seed：argon + zerotier + 中文；不含任何 onu-* 自研包
# 用法：在云编译 Configure 步骤 cat configs/xg040g-base.config >> .config && make defconfig
set -e
D=/mnt/build/OnuWRT-V2
F=$D/configs/xg040g-base.config

cat > "$F" <<'EOF'
# XG-040G 纯净 imm base seed（argon + zerotier + 中文）
# 用法: cat configs/xg040g-base.config >> .config && make defconfig
# 说明: 本阶段只构建 imm 基座；onu-* 自研包与 vendor blob 下一步再引入。

# --- target (armsr/armv8, aarch64_generic) ---
CONFIG_TARGET_armsr=y
CONFIG_TARGET_armsr_armv8=y
CONFIG_TARGET_armsr_armv8_DEVICE_generic=y

# --- LuCI: argon 主题 + 中文 ---
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_luci-i18n-base-zh-cn=y
CONFIG_PACKAGE_luci-base=y
CONFIG_PACKAGE_luci-lua-runtime=y
CONFIG_PACKAGE_rpcd-mod-luci=y

# --- zerotier (含中文界面) ---
CONFIG_PACKAGE_zerotier=y
CONFIG_PACKAGE_luci-app-zerotier=y
CONFIG_PACKAGE_luci-i18n-zerotier-zh-cn=y

# --- 基础系统（imm 基座）---
CONFIG_PACKAGE_procd=y
CONFIG_PACKAGE_netifd=y
CONFIG_PACKAGE_ubus=y
CONFIG_PACKAGE_ubusd=y
CONFIG_PACKAGE_rpcd=y
CONFIG_PACKAGE_busybox=y
CONFIG_PACKAGE_base-files=y
CONFIG_PACKAGE_opkg=y
CONFIG_PACKAGE_firewall4=y
CONFIG_PACKAGE_dnsmasq-full=y

# --- 组播/网络内核模块（后续 onu-mcast/ssrplus 前置，先留）---
CONFIG_PACKAGE_kmod-nf-conntrack=y
CONFIG_PACKAGE_kmod-nf-nat=y
CONFIG_PACKAGE_kmod-nf-flow=y
CONFIG_PACKAGE_kmod-nft-core=y
CONFIG_PACKAGE_kmod-nf-tproxy=y
CONFIG_PACKAGE_kmod-nft-tproxy=y
CONFIG_PACKAGE_kmod-nf-socket=y
CONFIG_PACKAGE_kmod-nft-socket=y
CONFIG_PACKAGE_kmod-ipt-ipset=y

# --- 不编 initramfs，只要 kmod ---
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set
EOF

echo "=== 生成: $F ==="
wc -l "$F"
echo "=== 与现有 seed 差异（自研包应只在新 seed 里没有） ==="
for p in luci-app-onu onu-rpcd onu-init onu-mcast onu-vendor-blob-base onu-vendor-blob-common onu-vendor-blob-xg040g; do
  echo "  $p: old=$(grep -c "CONFIG_PACKAGE_${p}=y" $D/configs/xg040g.config) new=$(grep -c "CONFIG_PACKAGE_${p}" $F)"
done
echo "=== 新 seed 关键项 ==="
grep -E 'argon|zerotier|zh-cn' "$F"
echo "STEP_BASE_SEED_OK"
