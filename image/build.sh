#!/bin/bash
# onuwrt-arm64-sdk 完整构建 —— 一个大过程，三阶段顺序执行
#   STEP 1 编译：arm64 内核(6.6.23 kmod) + rootfs 基座
#   STEP 2 整合+重新打包：把 ipk 装进基座 rootfs，mksquashfs -> rootfs.sqfs
#   STEP 3 打包：内核(FIT/DTB) + rootfs -> onu-mainimg-40m.bin
#
# 内核镜像沿用已验证的 V33（base-mainimg 内，能起 6.6.23），本链不重编 vmlinux；
# STEP 1 的“编译内核”指编译配套 kmod（vermagic 6.6.23 SMP mod_unload aarch64）+ 基础 rootfs。
set -e
SDK=/mnt/build2/onuwrt-arm64-sdk
IMG=$SDK/image
MODEL=${MODEL:-xg040g}   # 编译选型：版本号按此型号自动生成（也可在 .config 里选型号 blob）
export MODEL
R=$SDK/build_dir/target-aarch64_generic_musl/root-armsr

only=${1:-all}   # all | 1 | 2 | 3

echo "##############################################"
echo "# onuwrt-arm64-sdk 完整构建（三步大过程）: $only"
echo "##############################################"

step1_compile() {
  echo "=== STEP 1/3 编译 arm64 内核及 rootfs 基座 ==="
  cd "$SDK"
  # 型号 seed 引入（幂等）
  if ! grep -q '^CONFIG_PACKAGE_onu-vendor-blob-xg040g=y' .config 2>/dev/null; then
    cat "configs/${MODEL}.config" >> .config
  fi
  make defconfig
  make -j2 toolchain/compile
  make -j2 target/linux/compile     # 内核 6.6.23 + kmod（不产 vmlinux）
  make -j2 \
    package/luci-app-onu/compile \
    package/onu-rpcd/compile \
    package/onu-init/compile \
    package/onu-mcast/compile \
    package/onu-vendor-blob-common/compile \
    package/onu-vendor-blob-${MODEL}/compile \
    package/onu-vendor-blob-base/compile
  echo "STEP1 OK: kmod + 自研/blob ipk 已产出（基座就绪）"
}

step2_repack_rootfs() {
  echo "=== STEP 2/3 整合 rootfs 并重新打包 ==="
  cd "$SDK"
  make package/install              # ipk 装进 root-armsr，基座 + blob 层整合
  bash "$IMG/build-rootfs.sh"       # mksquashfs -> rootfs.sqfs（40MB 槽内校验）
  echo "STEP2 OK: $IMG/rootfs.sqfs"
}

step3_pack_image() {
  echo "=== STEP 3/3 内核 + rootfs 打包成最终镜像 ==="
  bash "$IMG/build-kernel.sh"       # base FIT 骨架 + 40MB DTB -> kernel.bin
  bash "$IMG/build-image.sh"        # kernel.bin + rootfs.sqfs -> onu-mainimg-40m.bin
  echo "STEP3 OK: $IMG/onu-mainimg-40m.bin"
}

case "$only" in
  1)   step1_compile ;;
  2)   step2_repack_rootfs ;;
  3)   step3_pack_image ;;
  all) step1_compile; step2_repack_rootfs; step3_pack_image ;;
  *)   echo "usage: $0 [all|1|2|3]"; exit 1 ;;
esac
echo "########## 完成 ##########"
